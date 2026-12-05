/** 短提示队列：同一来源同一条只展示一次，最多排队 8 条。 */
export type ActivityKind = 'information' | 'completion' | 'deadline' | 'failure';
export interface ActivityEvent {
  source: string;
  id: string;
  title: string;
  kind: ActivityKind;
  createdAt: number;
  expiresAt: number;
  durationMs: number;
}
export interface ActivityInput {
  source: string;
  id: string;
  title: string;
  kind?: ActivityKind;
  ttlMs?: number;
  expiresAt?: string | number;
}
const MAX_TITLE = 160, MAX_ID = 128, MAX_SOURCE = 64, PRESENT_MS = 5000, QUEUE_LIMIT = 8, SEEN_LIMIT = 256;
const text = (value: unknown): value is string => typeof value === 'string' && !!value.trim();
export class ActivityCenter {
  current: ActivityEvent | null = null;
  private queue: ActivityEvent[] = [];
  private seen = new Set<string>();
  private currentUntil = 0;
  /** 返回是否真正入队；重复、过期或格式非法都会被丢弃。 */
  push(input: ActivityInput, now = Date.now()): boolean {
    const source = input.source?.trim(), id = input.id?.trim(), title = input.title?.trim();
    if (!text(source) || source.length > MAX_SOURCE || !text(id) || id.length > MAX_ID || !text(title) || title.length > MAX_TITLE) return false;
    const key = `${source}\u0000${id}`;
    if (this.seen.has(key)) return false;
    const expiresRaw = typeof input.expiresAt === 'string' ? Date.parse(input.expiresAt) : input.expiresAt;
    const expiresAt = Number.isFinite(expiresRaw) ? Number(expiresRaw) : now + 60_000;
    if (!Number.isFinite(expiresAt) || expiresAt <= now) return false;
    const durationMs = Math.min(10_000, Math.max(1_000, input.ttlMs || PRESENT_MS));
    const event: ActivityEvent = { source, id, title, kind: input.kind || 'information', createdAt: now, expiresAt: Math.min(expiresAt, now + 60_000), durationMs };
    this.seen.add(key);
    if (this.seen.size > SEEN_LIMIT) this.seen.delete(this.seen.values().next().value as string);
    if (!this.current) { this.current = event; this.currentUntil = now + durationMs; return true; }
    if (this.queue.length >= QUEUE_LIMIT) this.queue.shift();
    this.queue.push(event);
    return true;
  }
  /** 到展示时长切下一条；超过 60 秒未轮到的排队事件直接丢弃。 */
  tick(now = Date.now()): boolean {
    let changed = false;
    while (this.current && now >= this.currentUntil) {
      this.current = null; changed = true;
      while (this.queue.length) {
        const next = this.queue.shift()!;
        if (next.expiresAt > now) { this.current = next; this.currentUntil = now + next.durationMs; break; }
      }
    }
    return changed;
  }
  get pendingCount(): number { return this.queue.length; }
  clear(): void { this.current = null; this.queue = []; this.currentUntil = 0; }
}
