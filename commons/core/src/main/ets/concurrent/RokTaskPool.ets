import { ArkTSUtils, lang, taskpool, util } from '@kit.ArkTS';
import { CoreLogger } from '../store/CoreLogger';
import { CodeHighlightLine, tokenizeCodeLines } from '../syntax/RokCodeHighlighter';

@Concurrent
function concurrentTokenizeCode(code: string, langId: string, maxLines: number): Array<CodeHighlightLine> {
  return tokenizeCodeLines(code, langId, maxLines);
}

@Concurrent
function concurrentDecodeBase64(b64: string): Uint8Array {
  return new util.Base64Helper().decodeSync(b64);
}

@Concurrent
function concurrentEncodeBase64(bytes: Uint8Array): string {
  return new util.Base64Helper().encodeToStringSync(bytes);
}

@Concurrent
function concurrentParseJsonSendable(rawJson: string): lang.ISendable | null {
  if (typeof ArkTSUtils.ASON.parse !== 'function') {
    return JSON.parse(rawJson) as lang.ISendable | null;
  }
  return ArkTSUtils.ASON.parse(rawJson);
}

export class RokTaskPool {
  static async parseJsonSendableAsync(rawJson: string): Promise<Object | null> {
    if (rawJson.length >= 16 * 1024) {
      try {
        const task = new taskpool.Task(concurrentParseJsonSendable, rawJson);
        return await taskpool.execute(task, taskpool.Priority.MEDIUM) as lang.ISendable | null;
      } catch (error) { CoreLogger.warn('taskpool', 'parseJson', error as Error); }
    }
    return concurrentParseJsonSendable(rawJson);
  }

  static async decodeBase64Async(b64: string): Promise<Uint8Array> {
    if (b64.length >= 32 * 1024) {
      try {
        const task = new taskpool.Task(concurrentDecodeBase64, b64);
        return await taskpool.execute(task, taskpool.Priority.MEDIUM) as Uint8Array;
      } catch (error) { CoreLogger.warn('taskpool', 'decode', error as Error); }
    }
    return concurrentDecodeBase64(b64);
  }

  static async encodeBase64Async(bytes: Uint8Array): Promise<string> {
    if (bytes.byteLength >= 32 * 1024) {
      try {
        const task = new taskpool.Task(concurrentEncodeBase64, bytes);
        task.setTransferList([]);
        return await taskpool.execute(task, taskpool.Priority.MEDIUM) as string;
      } catch (error) { CoreLogger.warn('taskpool', 'encode', error as Error); }
    }
    return concurrentEncodeBase64(bytes);
  }

  static async tokenizeCodeAsync(code: string, langId: string, maxLines: number = 2500): Promise<Array<CodeHighlightLine>> {
    if (code.length < 1800) {
      return tokenizeCodeLines(code, langId, maxLines);
    }
    try {
      const task = new taskpool.Task(concurrentTokenizeCode, code, langId, maxLines);
      const res = await taskpool.execute(task, taskpool.Priority.MEDIUM);
      return res as Array<CodeHighlightLine>;
    } catch (error) {
      CoreLogger.warn('taskpool', 'highlight', error as Error);
      return tokenizeCodeLines(code, langId, maxLines);
    }
  }
}
