// Minimal client for PPSSPP's WebSocket debugger. Node 22+, no dependencies.
// Memory, screenshots, buttons, save states and frame steps. Never registers, breakpoints or disassembly.
const PORT = process.env.PPSSPP_PORT ?? '47800';
export const FRAME_US = 1e6 * 1001 / 60000;

export class Emu {
  #next = 1; #waiting = new Map(); #events = [];

  static async open(port = PORT) {
    const emu = new Emu();
    emu.ws = new WebSocket(`ws://127.0.0.1:${port}/debugger`, 'debugger.ppsspp.org');
    await new Promise((ok, no) => {
      emu.ws.onopen = ok;
      emu.ws.onerror = () => no(new Error(`no PPSSPP debugger on port ${port}; run tools/emu/start.ps1`));
    });
    emu.ws.onmessage = (m) => emu.#receive(JSON.parse(m.data));
    return emu;
  }

  #receive(msg) {
    const w = msg.ticket && this.#waiting.get(msg.ticket);
    if (w) {
      this.#waiting.delete(msg.ticket);
      msg.event === 'error' ? w.no(new Error(msg.message)) : w.ok(msg);
    }
    this.#events = this.#events.filter((e) => e.name !== msg.event || (e.ok(msg), false));
  }

  call(event, params = {}) {
    const ticket = `t${this.#next++}`;
    return new Promise((ok, no) => {
      this.#waiting.set(ticket, { ok, no });
      this.ws.send(JSON.stringify({ event, ticket, ...params }));
      setTimeout(() => this.#waiting.delete(ticket) && no(new Error(`${event} timed out`)), 30000).unref();
    });
  }

  event(name) {
    return new Promise((ok) => this.#events.push({ name, ok }));
  }

  async pause() {
    if ((await this.call('cpu.status')).stepping) return;
    const stopped = this.event('cpu.stepping');
    this.ws.send('{"event":"cpu.stepping"}');
    await stopped;
  }

  resume() { this.ws.send('{"event":"cpu.resume"}'); }

  /**
   * Runs exactly `frames` display frames of emulated time, then stops.
   * PPSSPP can drop a deadline (seen while the game loads), so the clock is checked too.
   * Returns how many microseconds it overshot; 0 means the step was exact.
   */
  async frames(frames = 1) {
    const start = (await this.call('cpu.status')).us;
    const target = start + Math.round(frames * FRAME_US);
    let stopped = false;
    this.event('cpu.stepping').then(() => { stopped = true; });
    await this.call('cpu.runUntilTime', { us: target });
    for (let wait = 1; ; wait = Math.min(wait * 2, 50)) {
      await new Promise((r) => setTimeout(r, wait));
      const s = await this.call('cpu.status');
      if (s.stepping && s.us >= target) return Math.max(0, s.us - target > 1000 ? s.us - target : 0);
      if (s.stepping && stopped) {          // Stopped early: ask for the rest.
        stopped = false;
        this.event('cpu.stepping').then(() => { stopped = true; });
        await this.call('cpu.runUntilTime', { us: target });
      } else if (!s.stepping && s.us > target + 100000) {
        await this.pause();
        const over = (await this.call('cpu.status')).us - target;
        this.overshoots = (this.overshoots ?? 0) + 1;
        return over;
      }
    }
  }

  buttons(state) { return this.call('input.buttons.send', { buttons: state }); }

  /** Holds a button for `hold` frames, then runs `after` more. Leaves the CPU stopped. */
  async tap(button, hold = 4, after = 20) {
    await this.buttons({ [button]: true });
    await this.frames(hold);
    await this.buttons({ [button]: false });
    await this.frames(after);
  }

  async read(address, size) {
    const parts = [];
    for (let at = 0; at < size; at += 0x100000) {
      const r = await this.call('memory.read', { address: address + at, size: Math.min(0x100000, size - at) });
      parts.push(Buffer.from(r.base64, 'base64'));
    }
    return Buffer.concat(parts);
  }

  /** Needs the CPU stopped. */
  async screenshot() {
    // 'base64' would be raw pixels; 'uri' is a PNG.
    const r = await this.call('gpu.buffer.screenshot', { type: 'uri' });
    return Buffer.from(r.uri.split(',')[1], 'base64');
  }

  close() { this.ws.close(); }
}
