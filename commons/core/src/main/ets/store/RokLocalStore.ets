import { CoreLogger } from './CoreLogger';
import { common } from '@kit.AbilityKit';
import { preferences, relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { textProcessing } from '@kit.NaturalLanguageKit';
import { cloneAgent, cloneEntry } from '../types/RokClone';
import { DiagnosticEventItem, RokAgentSummary, SearchMatchItem, TranscriptAttachment, TranscriptEntry, TranscriptWindowPage } from '../types/RokTypes';

const encoder = new util.TextEncoder();
const CJK = /[\u3400-\u9fff]/;
const FTS_WORDS_SEPARATOR: string = '\n\u001f';
async function segmentWords(text: string): Promise<Array<string>> {
  const words: Array<string> = [];
  try {
    if ((typeof canIUse !== 'function' || canIUse('SystemCapability.AI.NaturalLanguage.TextProcessing')) &&
      typeof textProcessing?.getWordSegment === 'function') {
      for (const seg of await textProcessing.getWordSegment(text)) {
        const word = seg.word?.trim();
        if (word) words.push(word);
      }
    }
  } catch { return []; }
  return words;
}
function exceedsRowLimit(rowJson: string): boolean {
  return rowJson.length > 900000 || (rowJson.length > 300000 && encoder.encodeInto(rowJson).length > 900000);
}
function oversizedData(url: string): boolean { return url.length > 32768 && /^data:/i.test(url); }
/** Inline image data is refetched by path, so a cached row keeps the reference without the bytes. */
function withoutInlineData(entry: TranscriptEntry): TranscriptEntry {
  if (!entry.attachments.some((ref: TranscriptAttachment): boolean => oversizedData(ref.url))) return entry;
  const copy = cloneEntry(entry);
  copy.attachments = entry.attachments.map((ref: TranscriptAttachment): TranscriptAttachment => {
    if (!oversizedData(ref.url)) return ref;
    const bare: TranscriptAttachment = { name: ref.name, path: ref.path, sourcePath: ref.sourcePath, mimeType: ref.mimeType,
      sizeBytes: ref.sizeBytes, url: '', localUri: ref.localUri };
    return bare;
  });
  return copy;
}

export class RokLocalStore {
  private db?: relationalStore.RdbStore;
  private notificationPrefs?: preferences.Preferences;
  private diagnosticsPending: Promise<void> = Promise.resolve();
  private ftsAvailable: boolean = false;
  scope: string = '';

  async init(context: common.Context): Promise<void> {
    this.notificationPrefs = await preferences.getPreferences(context, 'rokbot_notification_cursors');
    const config: relationalStore.StoreConfig = { name: 'rokbot_native_v1.db', securityLevel: relationalStore.SecurityLevel.S3, encrypt: true };
    const db = await relationalStore.getRdbStore(context, config);
    await db.executeSql('CREATE TABLE IF NOT EXISTS agents_cache (scope TEXT PRIMARY KEY, payload TEXT NOT NULL)');
    await db.executeSql('DROP TABLE IF EXISTS transcripts_cache');
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS transcript_entries_v2 (scope TEXT NOT NULL, agent_id TEXT NOT NULL, ord INTEGER NOT NULL, entry_key TEXT NOT NULL, seq INTEGER NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(scope, agent_id, ord))'
    );
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS transcript_meta_v2 (scope TEXT NOT NULL, agent_id TEXT NOT NULL, next_before_seq INTEGER NOT NULL, has_more INTEGER NOT NULL, PRIMARY KEY(scope, agent_id))'
    );
    try {
      await db.executeSql(
        'CREATE VIRTUAL TABLE IF NOT EXISTS transcript_fts_v2 USING fts5(scope UNINDEXED, agent_id UNINDEXED, entry_id UNINDEXED, entry_ts UNINDEXED, content)'
      );
      this.ftsAvailable = true;
    } catch (error) { CoreLogger.warn('RokLocalStore', 'init', error as Error);
      this.ftsAvailable = false;
    }
    await db.executeSql('CREATE TABLE IF NOT EXISTS diagnostics_log (id INTEGER PRIMARY KEY, timestamp_ms INTEGER, category TEXT, name TEXT, detail TEXT)');
    await db.executeSql('CREATE TRIGGER IF NOT EXISTS trim_diagnostics AFTER INSERT ON diagnostics_log BEGIN DELETE FROM diagnostics_log WHERE id <= NEW.id - 500; END');
    this.db = db;
  }
  loadNotificationHistory(): Array<string> {
    const empty: Array<string> = [];
    if (!this.scope) return empty;
    const saved = this.notificationPrefs?.getSync(this.scope, empty);
    return Array.isArray(saved) ? saved as Array<string> : empty;
  }
  saveNotificationHistory(history: Array<string>): void {
    if (!this.notificationPrefs || !this.scope) return;
    this.notificationPrefs.putSync(this.scope, history);
    this.notificationPrefs.flushSync();
  }
  private store(): relationalStore.RdbStore {
    if (!this.db) throw new Error('Database not initialized');
    return this.db;
  }
  private async payload(sql: string, args: Array<string>): Promise<string> {
    const rows = await this.store().querySql(sql, args);
    try { return rows.goToFirstRow() ? rows.getString(0) : ''; } finally { rows.close(); }
  }
  async loadCachedAgents(): Promise<Array<RokAgentSummary>> {
    const text = await this.payload('SELECT payload FROM agents_cache WHERE scope=?', [this.scope]);
    return text ? JSON.parse(text) as Array<RokAgentSummary> : [];
  }
  async saveCachedAgents(agents: Array<RokAgentSummary>): Promise<void> {
    try {
      const rows = agents.map((agent: RokAgentSummary): RokAgentSummary => {
        if (!oversizedData(agent.avatarDataUrl)) return agent;
        const copy = cloneAgent(agent); copy.avatarDataUrl = ''; return copy;
      });
      await this.store().executeSql('INSERT OR REPLACE INTO agents_cache VALUES(?,?)', [this.scope, JSON.stringify(rows)]);
    } catch (error) { CoreLogger.warn('RokLocalStore', 'saveCachedAgents', error as Error); }
  }
  async loadCachedTranscript(agentId: string): Promise<TranscriptWindowPage> {
    const page: TranscriptWindowPage = { entries: [], nextBeforeSeq: 0, hasMore: false };
    try {
      const db = this.store();
      const rows = await db.querySql('SELECT payload FROM transcript_entries_v2 WHERE scope=? AND agent_id=? ORDER BY ord ASC', [this.scope, agentId]);
      try { while (rows.goToNextRow()) page.entries.push(JSON.parse(rows.getString(0)) as TranscriptEntry); } finally { rows.close(); }
      if (page.entries.length === 0) return page;
      const meta = await db.querySql('SELECT next_before_seq, has_more FROM transcript_meta_v2 WHERE scope=? AND agent_id=?', [this.scope, agentId]);
      try {
        if (meta.goToFirstRow()) { page.nextBeforeSeq = meta.getLong(0); page.hasMore = meta.getLong(1) !== 0; }
      } finally { meta.close(); }
      return page;
    } catch (error) { CoreLogger.warn('RokLocalStore', 'loadCachedTranscript', error as Error);
      const empty: TranscriptWindowPage = { entries: [], nextBeforeSeq: 0, hasMore: false };
      return empty;
    }
  }
  private async buildFtsContent(text: string): Promise<string> {
    const content = text.slice(0, 8000);
    if (!CJK.test(text)) return content;
    const words = await segmentWords(text.slice(0, 2000));
    return words.length ? content + FTS_WORDS_SEPARATOR + words.join(' ') : content;
  }
  private async buildFtsMatchQuery(needle: string): Promise<string> {
    let words: Array<string>;
    if (needle.length >= 2 && /^[A-Za-z0-9_\s-]+$/.test(needle)) words = needle.split(/\s+/);
    else if (CJK.test(needle)) words = await segmentWords(needle);
    else return '';
    const terms: Array<string> = [];
    for (const word of words) {
      const clean = word.replace(/["'\u0000-\u001f\u007f-\u009f]/g, '').trim();
      if (clean) terms.push('"' + clean + '"*');
    }
    return terms.join(' AND ');
  }
  async saveCachedTranscript(agentId: string, page: TranscriptWindowPage): Promise<void> {
    try {
      const db = this.store(); const scope = this.scope;
      let entries = page.entries.map(withoutInlineData);
      let hasMore = page.hasMore; let nextBeforeSeq = page.nextBeforeSeq;
      if (entries.length > 120) {
        entries = entries.slice(entries.length - 120); hasMore = true;
        if (entries[0].seq > 0) nextBeforeSeq = entries[0].seq;
      }
      const rows: Array<relationalStore.ValuesBucket> = []; const indexed: Array<relationalStore.ValuesBucket> = [];
      for (let i = 0; i < entries.length; i++) {
        const entry = entries[i]; const payload = JSON.stringify(entry);
        if (exceedsRowLimit(payload)) continue;
        const row: relationalStore.ValuesBucket = { scope: scope, agent_id: agentId, ord: i,
          entry_key: entry.id || entry.clientNonce || entry.renderKey || String(i), seq: entry.seq, payload: payload };
        rows.push(row);
        const text = entry.text.trim();
        if (!this.ftsAvailable || !text || entry.isInternalActivity) continue;
        const content = await this.buildFtsContent(text);
        const match: relationalStore.ValuesBucket = { scope: scope, agent_id: agentId,
          entry_id: entry.id || entry.renderKey || String(entry.seq), entry_ts: entry.timestampMs, content: content };
        indexed.push(match);
      }
      if (scope !== this.scope) return;
      db.beginTransaction();
      try {
        await db.executeSql('DELETE FROM transcript_entries_v2 WHERE scope=? AND agent_id=?', [scope, agentId]);
        if (rows.length > 0) await db.batchInsert('transcript_entries_v2', rows);
        await db.executeSql('INSERT OR REPLACE INTO transcript_meta_v2(scope, agent_id, next_before_seq, has_more) VALUES(?,?,?,?)',
          [scope, agentId, nextBeforeSeq, hasMore ? 1 : 0]);
        if (this.ftsAvailable) {
          await db.executeSql('DELETE FROM transcript_fts_v2 WHERE scope=? AND agent_id=?', [scope, agentId]);
          if (indexed.length > 0) await db.batchInsert('transcript_fts_v2', indexed);
        }
        db.commit();
      } catch (failure) {
        try { db.rollBack(); } catch (error) { CoreLogger.warn('RokLocalStore', 'saveCachedTranscript', error as Error); }
        throw failure as Error;
      }
    } catch (error) { this.recordDiagnostic('cache', 'save-transcript', (error as Error).message); }
  }
  async searchCachedTranscripts(query: string, agentId: string = ''): Promise<Array<SearchMatchItem>> {
    const out: Array<SearchMatchItem> = [];
    const needle = query.trim(); const scope = this.scope;
    if (!this.db || !scope || !needle || !this.ftsAvailable) return out;
    try {
      const names = new Map<string, string>();
      for (const agent of await this.loadCachedAgents()) names.set(agent.id, agent.name);
      const snippet = (content: string): string => {
        const suffix = content.lastIndexOf(FTS_WORDS_SEPARATOR);
        const text = suffix >= 0 ? content.slice(0, suffix) : content;
        const at = text.toLowerCase().indexOf(needle.toLowerCase());
        if (at < 0) return text.slice(0, 140);
        const start = Math.max(0, at - 28); const end = Math.min(text.length, at + needle.length + 76);
        return (start > 0 ? '…' : '') + text.slice(start, end).replace(/\s+/g, ' ') + (end < text.length ? '…' : '');
      };
      const scoped = agentId ? ' AND agent_id=?' : '';
      const run = async (where: string, term: string, prefix: string): Promise<void> => {
        const args = agentId ? [term, scope, agentId] : [term, scope];
        const rows = await this.store().querySql('SELECT agent_id, entry_id, entry_ts, content FROM transcript_fts_v2 WHERE ' + where +
          ' AND scope=?' + scoped + ' ORDER BY entry_ts DESC LIMIT 40', args);
        try {
          while (rows.goToNextRow()) {
            const owner = rows.getString(0); const entryId = rows.getString(1);
            const match: SearchMatchItem = { id: prefix + owner + '_' + entryId, agentId: owner, agentName: names.get(owner) ?? '', entryId: entryId,
              title: names.get(owner) ?? 'RokBot', snippet: snippet(rows.getString(3)), role: 'assistant', timestampMs: rows.getLong(2), mediaUrl: '' };
            out.push(match);
          }
        } finally { rows.close(); }
      };
      const matchQuery = await this.buildFtsMatchQuery(needle);
      if (matchQuery) {
        try { await run('transcript_fts_v2 MATCH ?', matchQuery, 'fts_'); }
        catch (error) { CoreLogger.warn('RokLocalStore', 'ftsMatch', error as Error); }
      }
      if (out.length === 0) await run('content LIKE ?', '%' + needle + '%', 'fts_like_');
    } catch (error) { CoreLogger.warn('RokLocalStore', 'searchCachedTranscripts', error as Error); }
    return scope === this.scope ? out : [];
  }
  async forget(scope: string): Promise<void> {
    if (this.notificationPrefs) { this.notificationPrefs.deleteSync(scope); this.notificationPrefs.flushSync(); }
    await this.store().executeSql('DELETE FROM agents_cache WHERE scope=?', [scope]);
    await this.store().executeSql('DELETE FROM transcript_entries_v2 WHERE scope=?', [scope]);
    await this.store().executeSql('DELETE FROM transcript_meta_v2 WHERE scope=?', [scope]);
    if (this.ftsAvailable) await this.store().executeSql('DELETE FROM transcript_fts_v2 WHERE scope=?', [scope]);
  }
  recordDiagnostic(category: string, name: string, detail: string): void {
    const now = Date.now();
    const safe = CoreLogger.redact(detail);
    this.diagnosticsPending = this.diagnosticsPending.then(async (): Promise<void> => {
      await this.store().executeSql('INSERT INTO diagnostics_log(timestamp_ms,category,name,detail) VALUES(?,?,?,?)',
        [now, category.slice(0, 80), name.slice(0, 120), safe.slice(0, 1500)]);
    }).catch((error: Error): void => CoreLogger.warn('diagnostics', 'persist', error));
  }
  async listDiagnostics(): Promise<Array<DiagnosticEventItem>> {
    await this.diagnosticsPending;
    const rows = await this.store().querySql('SELECT timestamp_ms,category,name,detail FROM diagnostics_log ORDER BY id DESC LIMIT 500');
    const items: Array<DiagnosticEventItem> = [];
    try {
      while (rows.goToNextRow()) {
        const item: DiagnosticEventItem = { timestampMs: rows.getLong(0), category: rows.getString(1), name: rows.getString(2), detail: rows.getString(3) };
        items.push(item);
      }
    } finally { rows.close(); }
    return items;
  }
}
