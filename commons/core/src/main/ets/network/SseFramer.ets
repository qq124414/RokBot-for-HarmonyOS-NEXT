export interface EventBlock { id?: string; event: string; data: string; }
export class SseFramer {
  private buffer: string = '';
  push(chunk: string): Array<EventBlock> {
    this.buffer += chunk;
    const blocks: Array<EventBlock> = [];
    let match = /\r?\n\r?\n/.exec(this.buffer);
    while (match) {
      const frame: EventBlock = { event: 'message', data: '' };
      const lines: Array<string> = [];
      if (match.index > 16 * 1024 * 1024) throw new Error('SSE frame too large');
      for (const line of this.buffer.slice(0, match.index).split(/\r?\n/)) {
        const colon = line.indexOf(':');
        const name = colon < 0 ? line : line.slice(0, colon);
        const value = colon < 0 ? '' : line.slice(colon + 1).replace(/^ /, '');
        if (name === 'id' && !value.includes('\u0000')) frame.id = value;
        if (name === 'event') frame.event = value || 'message';
        if (name === 'data') lines.push(value);
      }
      frame.data = lines.join('\n');
      if (lines.length || frame.id !== undefined) blocks.push(frame);
      this.buffer = this.buffer.slice(match.index + match[0].length);
      match = /\r?\n\r?\n/.exec(this.buffer);
    }
    if (this.buffer.length > 16 * 1024 * 1024) throw new Error('SSE frame too large');
    return blocks;
  }
}
