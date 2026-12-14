import { collections, lang } from '@kit.ArkTS';

export type Fields = Record<string, Object>;

export function isList(value?: Object | null): boolean {
  return Array.isArray(value) || value instanceof collections.Array;
}
export function isFields(value?: Object | null): boolean {
  return value !== null && typeof value === 'object' && !isList(value);
}
export function fields(value?: Object | null): Fields {
  const empty: Fields = {};
  return isFields(value) ? value as Fields : empty;
}
export function list(value?: Object): Array<Object> {
  if (value instanceof collections.Array) return Array.from(value as collections.Array<lang.ISendable>);
  return Array.isArray(value) ? value as Array<Object> : [];
}
export function strings(value?: Object): Array<string> { return list(value).filter((item: Object): boolean => typeof item === 'string') as Array<string>; }
export function str(value?: Object, fallback: string = ''): string { return typeof value === 'string' ? value as string : fallback; }
export function wireText(value?: Object, fallback: string = ''): string { return str(value).trim() || fallback; }
export function fieldRows(value?: Object): Array<Fields> { return list(value).filter(isFields).map(fields); }
export function num(value?: Object, fallback: number = 0): number {
  if (typeof value !== 'number' && typeof value !== 'string') return fallback;
  const number = Number(value);
  return Number.isFinite(number) ? number : fallback;
}
export function flag(value?: Object, fallback: boolean = false): boolean { return typeof value === 'boolean' ? value as boolean : fallback; }
export function timestamp(value?: Object): number {
  if (typeof value === 'string' && !/^\d+$/.test(value as string)) return Date.parse(value as string) || 0;
  return num(value);
}
export function messageOf(error: Object): string { return error instanceof Error ? error.message : String(error); }
export function idBody(id: string): Fields { const body: Fields = {}; body['id'] = id; return body; }
export function argument(name: string, value: Object): Fields { const body: Fields = {}; body[name] = value; return body; }
