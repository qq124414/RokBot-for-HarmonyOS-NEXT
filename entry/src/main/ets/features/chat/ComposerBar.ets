import { abilityAccessCtrl, common } from '@kit.AbilityKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { audio } from '@kit.AudioKit';
import { speechRecognizer } from '@kit.CoreSpeechKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { media } from '@kit.MediaKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { unifiedDataChannel } from '@kit.ArkData';
import {
  CollaborationServiceFilter,
  CollaborationServiceStateDialog,
  createCollaborationServiceMenuItems
} from '@kit.ServiceCollaborationKit';
import {
  DocType,
  DocumentScanner,
  DocumentScannerConfig,
  FilterId,
  SaveOption,
  ShootingMode
} from '@kit.VisionKit';
import { atomicWriteAsync, encodePcm16MonoWav, TranscriptEntry, UploadedAttachmentRef } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL, RokLocaleManager } from '../../theme/RokLocalize';
import { RokColor } from '../../theme/RokTheme';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokIcon } from '../../components/common/RokIcon';
import { ContextRingPill } from '../context/ContextRingPill';

@ComponentV2({ freezeWhenInactive: true })
export struct ComposerBar {
  @Param draftText: string = '';
  @Param agentId: string = '';
  @Param isGroupAgent: boolean = false;
  @Param entryCount: number = 0;
  @Param agentRunning: boolean = false;
  private get isDark(): boolean { return this.ui.effectiveDark; }
  @Param replyEntry: TranscriptEntry | null = null;
  @Param stagedAttachments: Array<UploadedAttachmentRef> = [];

  @Event onDraftChanged: (nextText: string) => void = () => {};
  @Event onFocusChanged: (focused: boolean) => void = () => {};
  @Event onSend: () => void = () => {};
  @Event onStopAgent: () => void = () => {};
  @Event onClearReply: () => void = () => {};
  @Event onAddAttachment: (uploaded: UploadedAttachmentRef) => void = () => {};
  @Event onRemoveAttachment: (index: number) => void = () => {};
  @Event onOpenContext: () => void = () => {};

  @Local uploadingFile: boolean = false;
  @Local dictating: boolean = false;
  @Local transcribing: boolean = false;
  @Local attachMenuShown: boolean = false;
  @Local docScannerOpen: boolean = false;
  @Local fullscreenEditorOpen: boolean = false;
  @Local ui: RokUiStateV2 = RokUiStateV2.connect();

  private capturer: audio.AudioCapturer | null = null;
  private avRecorder: media.AVRecorder | null = null;
  private avRecorderFile: fileIo.File | null = null;
  private avRecorderPath: string = '';
  private asrEngine: speechRecognizer.SpeechRecognitionEngine | null = null;
  private asrSessionId: string = '';
  private asrBaseDraft: string = '';
  private asrCommittedText: string = '';
  private asrLiveClause: string = '';
  private asrCarryPcm: Uint8Array = new Uint8Array(0);
  private pcmChunks: Array<Uint8Array> = [];
  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToDisappear(): void {
    void this.cancelDictation();
  }


  private getUiContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private canSend(): boolean {
    return !this.uploadingFile && (this.draftText.trim().length > 0 || this.stagedAttachments.length > 0);
  }

  private async attachLongTextAsDocument(): Promise<void> {
    const content = this.draftText.trim();
    if (content.length === 0 || this.uploadingFile) {
      return;
    }
    this.uploadingFile = true;
    try {
      const ctx = this.getUiContext();
      const fileName = 'pasted_' + String(Date.now()) + '.txt';
      const tempDest = ctx.cacheDir + '/' + fileName;
      const bytes = new util.TextEncoder().encodeInto(content);
      await atomicWriteAsync(tempDest, bytes.buffer as ArrayBuffer);
      const uploaded = await this.store.requireCore().uploadAttachmentFile(tempDest, fileName, 'text/plain');
      if (uploaded.ok && uploaded.path.length > 0) {
        this.onAddAttachment(uploaded);
        this.onDraftChanged('');
        this.fullscreenEditorOpen = false;
        RokHarmonyEffects.hapticSuccess();
        RokHarmonyEffects.showSnackBar(this.getUIContext(), RBL($r('app.string.u131_composer_long_text_attached')));
      }
      try { fileIo.unlinkSync(tempDest); } catch {}
    } catch (err) {
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        (err as Error).message || RBL($r('app.string.failed_to_upload_attachment')),
        true
      );
    } finally {
      this.uploadingFile = false;
    }
  }

  @Builder
  private buildFullscreenEditorSheet() {
    Column({ space: 12 }) {
      TextArea({
        placeholder: RBL($r('app.string.message')),
        text: this.draftText
      })
        .width('100%')
        .layoutWeight(1)
        .fontSize(16)
        .fontColor(RokColor.textPrimary)
        .placeholderColor(RokColor.textTertiary)
        .backgroundColor(RokColor.cardBg)
        .borderRadius(16)
        .padding(14)
        .onChange((val: string) => {
          this.onDraftChanged(val);
        })

      Row({ space: 10 }) {
        if (this.draftText.trim().length >= 800) {
          Button(RBL($r('app.string.u131_composer_attach_long_text')), { type: ButtonType.Capsule, stateEffect: true })
            .height(40)
            .fontSize(13)
            .fontColor(RokColor.blueAccent)
            .backgroundColor(RokColor.blueTint)
            .padding({ left: 14, right: 14 })
            .enabled(!this.uploadingFile)
            .clickEffect(RokHarmonyEffects.tactileLight())
            .onClick(() => {
              void this.attachLongTextAsDocument();
            })
        }
        Blank()
        Button(RBL($r('app.string.u131_composer_send')), { type: ButtonType.Capsule, stateEffect: true })
          .height(40)
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(RokColor.accentText)
          .backgroundColor(this.canSend() ? RokColor.accent : RokColor.inputBg)
          .padding({ left: 22, right: 22 })
          .enabled(this.canSend())
          .clickEffect(RokHarmonyEffects.tactileFirm())
          .onClick(() => {
            this.fullscreenEditorOpen = false;
            this.onSend();
          })
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: Math.max(20, this.ui.avoidBottomVp + 12) })
  }

  private async copyUriAndUpload(uri: string, fallbackName: string, mime: string): Promise<void> {
    this.uploadingFile = true;
    try {
      const ctx = this.getUiContext();
      const slashIdx = uri.lastIndexOf('/');
      const rawName = slashIdx >= 0 ? decodeURIComponent(uri.substring(slashIdx + 1)) : fallbackName;
      const safeName = rawName.length > 0 ? rawName : fallbackName;
      const tempDest = ctx.cacheDir + '/upload_' + String(Date.now()) + '_' + safeName.replace(/[^A-Za-z0-9._-]/g, '_');

      const srcFile = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
      const dstFile = fileIo.openSync(tempDest, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        await fileIo.copyFile(srcFile.fd, dstFile.fd);
      } finally {
        fileIo.closeSync(srcFile);
        fileIo.closeSync(dstFile);
      }

      const uploaded = await this.store.requireCore().uploadAttachmentFile(tempDest, safeName, mime);
      if (uploaded.ok && uploaded.path.length > 0) {
        this.onAddAttachment(uploaded);
      }
      try {
        fileIo.unlinkSync(tempDest);
      } catch {}
    } catch (err) {
      RokHarmonyEffects.showSnackBar(
        this.getUIContext(),
        (err as Error).message || RBL($r('app.string.failed_to_upload_attachment')),
        true
      );
    } finally {
      this.uploadingFile = false;
    }
  }

  private async pickPhotos(): Promise<void> {
    try {
      const photoPicker = new photoAccessHelper.PhotoViewPicker();
      const opts = new photoAccessHelper.PhotoSelectOptions();
      opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_VIDEO_TYPE;
      opts.maxSelectNumber = 6;
      const res = await photoPicker.select(opts);
      for (let i = 0; i < res.photoUris.length; i++) {
        await this.copyUriAndUpload(res.photoUris[i], 'photo_' + String(i + 1) + '.jpg', 'image/jpeg');
      }
    } catch {
      // User canceled
    }
  }

  private async pickDocuments(): Promise<void> {
    try {
      const docPicker = new picker.DocumentViewPicker(this.getUiContext());
      const opts = new picker.DocumentSelectOptions();
      opts.maxSelectNumber = 6;
      const uris = await docPicker.select(opts);
      for (let i = 0; i < uris.length; i++) {
        await this.copyUriAndUpload(uris[i], 'document_' + String(i + 1), 'application/octet-stream');
      }
    } catch {
      // User canceled
    }
  }

  private feedNpuAsrStream(chunk: Uint8Array): void {
    const engine = this.asrEngine;
    const sid = this.asrSessionId;
    if (engine === null || sid.length === 0) {
      return;
    }
    const merged = new Uint8Array(this.asrCarryPcm.byteLength + chunk.byteLength);
    if (this.asrCarryPcm.byteLength > 0) {
      merged.set(this.asrCarryPcm, 0);
    }
    merged.set(chunk, this.asrCarryPcm.byteLength);
    let offset = 0;
    // CoreSpeechKit writeAudio accepts 640B or 1280B PCM frames at 16kHz 16-bit mono
    while (offset + 1280 <= merged.byteLength) {
      try {
        engine.writeAudio(sid, merged.slice(offset, offset + 1280));
      } catch {}
      offset += 1280;
    }
    this.asrCarryPcm = offset < merged.byteLength ? merged.slice(offset) : new Uint8Array(0);
  }

  private async tryStartOnDeviceAsr(): Promise<void> {
    this.asrEngine = null;
    this.asrSessionId = '';
    this.asrCommittedText = '';
    this.asrLiveClause = '';
    this.asrCarryPcm = new Uint8Array(0);
    if (!canIUse('SystemCapability.AI.SpeechRecognizer')) {
      return;
    }
    try {
      const isZh = RokLocaleManager.isChinese();
      const extraCreate: Record<string, Object> = {
        'locate': isZh ? 'CN' : 'US',
        'recognizerMode': 'long'
      };
      const engine = await speechRecognizer.createEngine({
        language: isZh ? 'zh-CN' : 'en-US',
        online: 1,
        extraParams: extraCreate
      });
      const sid = 'rok_asr_' + String(Date.now());
      const listener: speechRecognizer.RecognitionListener = {
        onStart: (): void => {},
        onEvent: (): void => {},
        onResult: (_sessionId: string, res: speechRecognizer.SpeechRecognitionResult): void => {
          const text = (res.result ?? '').trim();
          if (text.length === 0) {
            return;
          }
          if (res.isFinal) {
            this.asrCommittedText += text;
            this.asrLiveClause = '';
          } else {
            this.asrLiveClause = text;
          }
          const combined = (this.asrCommittedText + this.asrLiveClause).trim();
          if (combined.length > 0) {
            const prefix = this.asrBaseDraft.length > 0 && !this.asrBaseDraft.endsWith(' ')
              ? this.asrBaseDraft + ' '
              : this.asrBaseDraft;
            this.onDraftChanged(prefix + combined);
          }
        },
        onComplete: (): void => {},
        onError: (): void => {}
      };
      engine.setListener(listener);
      const extraStart: Record<string, Object> = {
        'recognitionMode': 1,
        'maxAudioDuration': 60000
      };
      engine.startListening({
        sessionId: sid,
        audioInfo: {
          audioType: 'pcm',
          sampleRate: 16000,
          soundChannel: 1,
          sampleBit: 16
        },
        extraParams: extraStart
      });
      this.asrEngine = engine;
      this.asrSessionId = sid;
    } catch {
      this.asrEngine = null;
      this.asrSessionId = '';
    }
  }

  private stopOnDeviceAsr(cancelOnly: boolean): string {
    const engine = this.asrEngine;
    const sid = this.asrSessionId;
    this.asrEngine = null;
    this.asrSessionId = '';
    this.asrCarryPcm = new Uint8Array(0);
    if (engine !== null) {
      try {
        if (cancelOnly) {
          engine.cancel(sid);
        } else {
          engine.finish(sid);
        }
      } catch {}
      try {
        engine.shutdown();
      } catch {}
    }
    const finalNpuText = (this.asrCommittedText + this.asrLiveClause).trim();
    this.asrCommittedText = '';
    this.asrLiveClause = '';
    return finalNpuText;
  }

  private async toggleDictation(): Promise<void> {
    if (this.dictating) {
      await this.finishDictationAndTranscribe();
      return;
    }
    try {
      const atMgr = abilityAccessCtrl.createAtManager();
      const perm = await atMgr.requestPermissionsFromUser(this.getUiContext(), ['ohos.permission.MICROPHONE']);
      if (perm.authResults.length === 0 || perm.authResults[0] !== 0) {
        return;
      }
      this.asrBaseDraft = this.draftText;
      await this.tryStartOnDeviceAsr();
      const streamInfo: audio.AudioStreamInfo = {
        samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
        channels: audio.AudioChannel.CHANNEL_1,
        sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
        encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
      };
      const capInfo: audio.AudioCapturerInfo = {
        source: audio.SourceType.SOURCE_TYPE_MIC,
        capturerFlags: 0
      };
      this.pcmChunks = [];
      try {
        const cap = await audio.createAudioCapturer({ streamInfo: streamInfo, capturerInfo: capInfo });
        cap.on('readData', (buffer: ArrayBuffer) => {
          const copy = new Uint8Array(buffer.byteLength);
          copy.set(new Uint8Array(buffer));
          this.feedNpuAsrStream(copy);
          if (this.pcmChunks.length < 1500) {
            this.pcmChunks.push(copy);
          }
        });
        await cap.start();
        this.capturer = cap;
      } catch {
        const recPath = this.getUiContext().cacheDir + '/dictation_' + String(Date.now()) + '.m4a';
        const recFile = fileIo.openSync(recPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
        const rec = await media.createAVRecorder();
        await rec.prepare({
          audioSourceType: media.AudioSourceType.AUDIO_SOURCE_TYPE_MIC,
          profile: {
            audioBitrate: 64000,
            audioChannels: 1,
            audioCodec: media.CodecMimeType.AUDIO_AAC,
            audioSampleRate: 16000,
            fileFormat: media.ContainerFormatType.CFT_MPEG_4A
          },
          url: 'fd://' + String(recFile.fd)
        });
        await rec.start();
        this.avRecorder = rec;
        this.avRecorderFile = recFile;
        this.avRecorderPath = recPath;
      }
      this.dictating = true;
      RokHarmonyEffects.hapticTap();
    } catch {
      await this.cancelDictation();
    }
  }

  private async cancelDictation(): Promise<void> {
    this.dictating = false;
    this.stopOnDeviceAsr(true);
    if (this.capturer !== null) {
      const cap = this.capturer;
      this.capturer = null;
      try {
        await cap.stop();
      } catch {}
      try {
        await cap.release();
      } catch {}
    }
    if (this.avRecorder !== null) {
      const rec = this.avRecorder;
      this.avRecorder = null;
      try { await rec.stop(); } catch {}
      try { await rec.release(); } catch {}
    }
    if (this.avRecorderFile !== null) {
      try { fileIo.closeSync(this.avRecorderFile); } catch {}
      this.avRecorderFile = null;
    }
    if (this.avRecorderPath.length > 0) {
      try { fileIo.unlinkSync(this.avRecorderPath); } catch {}
      this.avRecorderPath = '';
    }
    this.pcmChunks = [];
  }

  private async finishDictationAndTranscribe(): Promise<void> {
    this.dictating = false;
    if (this.avRecorder !== null) {
      const rec = this.avRecorder;
      const recordedPath = this.avRecorderPath;
      this.avRecorder = null;
      this.avRecorderPath = '';
      try { await rec.stop(); } catch {}
      try { await rec.release(); } catch {}
      if (this.avRecorderFile !== null) {
        try { fileIo.closeSync(this.avRecorderFile); } catch {}
        this.avRecorderFile = null;
      }
      this.stopOnDeviceAsr(true);
      if (recordedPath.length > 0) {
        this.transcribing = true;
        try {
          const text = await this.store.requireCore().transcribeAudioFile(recordedPath);
          if (text.trim().length > 0) {
            const prefix = this.draftText.length > 0 && !this.draftText.endsWith(' ') ? this.draftText + ' ' : this.draftText;
            this.onDraftChanged(prefix + text.trim());
          }
        } catch {} finally {
          try { fileIo.unlinkSync(recordedPath); } catch {}
          this.transcribing = false;
        }
      }
      return;
    }
    if (this.capturer !== null) {
      const cap = this.capturer;
      this.capturer = null;
      try {
        await cap.stop();
      } catch {}
      try {
        await cap.release();
      } catch {}
    }
    const npuText = this.stopOnDeviceAsr(false);
    if (npuText.length > 0) {
      this.pcmChunks = [];
      const prefix = this.asrBaseDraft.length > 0 && !this.asrBaseDraft.endsWith(' ')
        ? this.asrBaseDraft + ' '
        : this.asrBaseDraft;
      this.onDraftChanged(prefix + npuText);
      return;
    }
    let totalBytes = 0;
    for (let i = 0; i < this.pcmChunks.length; i++) {
      totalBytes += this.pcmChunks[i].byteLength;
    }
    if (totalBytes < 1600) {
      this.pcmChunks = [];
      return;
    }
    this.transcribing = true;
    const wavPath = this.getUiContext().cacheDir + '/dictation_' + String(Date.now()) + '.wav';
    try {
      const wavBytes = encodePcm16MonoWav(this.pcmChunks, 16000);
      this.pcmChunks = [];
      const wavFile = fileIo.openSync(wavPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      try {
        fileIo.writeSync(wavFile.fd, wavBytes.buffer.slice(wavBytes.byteOffset, wavBytes.byteOffset + wavBytes.byteLength));
      } finally {
        fileIo.closeSync(wavFile);
      }
      const text = await this.store.requireCore().transcribeAudioFile(wavPath);
      if (text.trim().length > 0) {
        const prefix = this.draftText.length > 0 && !this.draftText.endsWith(' ') ? this.draftText + ' ' : this.draftText;
        this.onDraftChanged(prefix + text.trim());
      }
    } catch {
      // Ignore transcription failure
    } finally {
      try {
        fileIo.unlinkSync(wavPath);
      } catch {}
      this.transcribing = false;
    }
  }

  private handleUnifiedDrop(event: DragEvent): void {
    try {
      const data = event.getData();
      if (!data) {
        return;
      }
      const records = data.getRecords();
      for (let i = 0; i < records.length; i++) {
        const rec = records[i];
        if (rec instanceof unifiedDataChannel.Image) {
          if (rec.imageUri && rec.imageUri.length > 0) {
            void this.copyUriAndUpload(rec.imageUri, 'dropped_image.jpg', 'image/jpeg');
          }
        } else if (rec instanceof unifiedDataChannel.File) {
          if (rec.uri && rec.uri.length > 0) {
            void this.copyUriAndUpload(rec.uri, 'dropped_file', 'application/octet-stream');
          }
        } else if (rec instanceof unifiedDataChannel.Hyperlink) {
          if (rec.url && rec.url.length > 0) {
            const next = this.draftText.length > 0 ? this.draftText + '\n' + rec.url : rec.url;
            this.onDraftChanged(next);
          }
        } else if (rec instanceof unifiedDataChannel.PlainText) {
          if (rec.textContent && rec.textContent.length > 0) {
            const next = this.draftText.length > 0 ? this.draftText + '\n' + rec.textContent : rec.textContent;
            this.onDraftChanged(next);
          }
        }
      }
    } catch {
      // Ignore unsupported drag record
    }
  }

  private canUseDocScanner(): boolean {
    try {
      return typeof canIUse === 'function' && canIUse('SystemCapability.AI.Component.DocScan');
    } catch {
      return false;
    }
  }

  private canUseCollaborationService(): boolean {
    try {
      return typeof canIUse === 'function' && canIUse('SystemCapability.Collaboration.Service');
    } catch {
      return false;
    }
  }

  private createDocScannerConfig(): DocumentScannerConfig {
    const cfg = new DocumentScannerConfig();
    cfg.supportType = [DocType.DOC, DocType.SHEET];
    cfg.isGallerySupported = true;
    cfg.defaultFilterId = FilterId.STRENGTHEN;
    cfg.defaultShootingMode = ShootingMode.MANUAL;
    cfg.isShareable = false;
    cfg.maxShotCount = 6;
    cfg.saveOptions = [SaveOption.JPG, SaveOption.PDF];
    return cfg;
  }

  private async openDocScanner(): Promise<void> {
    if (!this.canUseDocScanner()) {
      return;
    }
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      await atManager.requestPermissionsFromUser(this.getUiContext(), ['ohos.permission.CAMERA']);
    } catch {}
    this.docScannerOpen = true;
  }

  private async uploadScannedDocuments(saveType: SaveOption, uris: Array<string>): Promise<void> {
    const ext = saveType === SaveOption.PDF ? '.pdf' : (saveType === SaveOption.EXCEL ? '.xlsx' : '.jpg');
    const mime = saveType === SaveOption.PDF
      ? 'application/pdf'
      : (saveType === SaveOption.EXCEL
        ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
        : 'image/jpeg');
    for (let i = 0; i < uris.length; i++) {
      if (uris[i] && uris[i].length > 0) {
        await this.copyUriAndUpload(uris[i], 'scan_' + String(i + 1) + ext, mime);
      }
    }
  }

  private handleCollaborationState(stateCode: number, bufferType: string, buffer: ArrayBuffer): void {
    if (stateCode !== 0 || !buffer || buffer.byteLength <= 0) {
      return;
    }
    void (async (): Promise<void> => {
      this.uploadingFile = true;
      const ctx = this.getUiContext();
      const isVideo = bufferType.toLowerCase().includes('video');
      const ext = isVideo ? '.mp4' : '.jpg';
      const mime = isVideo ? 'video/mp4' : 'image/jpeg';
      const fileName = 'collab_' + String(Date.now()) + ext;
      const tempDest = ctx.cacheDir + '/' + fileName;
      try {
        await atomicWriteAsync(tempDest, buffer);
        const uploaded = await this.store.requireCore().uploadAttachmentFile(tempDest, fileName, mime);
        if (uploaded.ok && uploaded.path.length > 0) {
          RokHarmonyEffects.hapticSuccess();
          this.onAddAttachment(uploaded);
        }
      } catch (err) {
        RokHarmonyEffects.showSnackBar(
          this.getUIContext(),
          (err as Error).message || RBL($r('app.string.failed_to_upload_attachment')),
          true
        );
      } finally {
        try { fileIo.unlinkSync(tempDest); } catch {}
        this.uploadingFile = false;
      }
    })();
  }

  @Builder
  private buildDocScannerCover() {
    Column() {
      if (this.canUseDocScanner()) {
        DocumentScanner({
          scannerConfig: this.createDocScannerConfig(),
          onResult: (code: number, saveType: SaveOption, uris: Array<string>) => {
            this.docScannerOpen = false;
            if (code === 200 && uris && uris.length > 0) {
              void this.uploadScannedDocuments(saveType, uris);
            }
          }
        })
          .width('100%')
          .height('100%')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#000000')
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }

  @Builder
  private buildAttachMenu() {
    Menu() {
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.picture')).fontSize(18),
        content: RBL($r('app.string.photos_video'))
      })
        .onClick(() => {
          void this.pickPhotos();
        })
      MenuItem({
        symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.folder')).fontSize(18),
        content: RBL($r('app.string.files'))
      })
        .onClick(() => {
          void this.pickDocuments();
        })
      if (this.canUseDocScanner()) {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.barcode_viewfinder')).fontSize(18),
          content: RBL($r('app.string.scan_document'))
        })
          .onClick(() => {
            void this.openDocScanner();
          })
      }
      if (this.canUseCollaborationService()) {
        createCollaborationServiceMenuItems([CollaborationServiceFilter.ALL], 6)
      }
    }
  }

  build() {
    Column({ space: 6 }) {
      // Reply Banner Pill
      if (this.replyEntry !== null) {
        Row({ space: 8 }) {
          RokIcon({ name: 'reply', iconSize: 15, color: RokColor.textSecondary })
          Text(this.replyEntry.text)
            .fontSize(13)
            .fontColor(RokColor.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Row() {
            RokIcon({ name: 'close', iconSize: 14, color: RokColor.textTertiary })
          }
          .width(24)
          .height(24)
          .justifyContent(FlexAlign.Center)
          .onClick(() => this.onClearReply())
        }
        .width('100%')
        .padding({ left: 14, right: 10, top: 8, bottom: 8 })
        .backgroundColor(Color.Transparent)
        .backgroundEffect(RokHarmonyEffects.suggestionGlassEffect(this.isDark, false))
        .borderRadius(16)
        .border({ width: 0.6, color: RokColor.glassBorder })
        .transition(RokHarmonyEffects.inlineCardTransition())
      }

      // Staged Attachment Pills
      if (this.stagedAttachments.length > 0 || this.uploadingFile) {
        Scroll() {
          Row({ space: 8 }) {
            Repeat<UploadedAttachmentRef>(this.stagedAttachments)
              .each((ri: RepeatItem<UploadedAttachmentRef>) => {
              Row({ space: 6 }) {
                RokIcon({ name: 'paperclip', iconSize: 13, color: RokColor.textSecondary })
                Text(ri.item.name)
                  .fontSize(12)
                  .fontColor(RokColor.textPrimary)
                  .maxLines(1)
                  .constraintSize({ maxWidth: 150 })
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Row() {
                  RokIcon({ name: 'close', iconSize: 12, color: RokColor.textTertiary })
                }
                .onClick(() => this.onRemoveAttachment(ri.index))
              }
              .height(30)
              .padding({ left: 10, right: 8 })
              .backgroundColor(Color.Transparent)
              .backgroundEffect(RokHarmonyEffects.suggestionGlassEffect(this.isDark, false))
              .borderRadius(15)
              .border({ width: 0.6, color: RokColor.glassBorder })
            })
              .key((att: UploadedAttachmentRef, idx: number) => att.path + '_' + String(idx))

            if (this.uploadingFile) {
              Row({ space: 6 }) {
                LoadingProgress().width(14).height(14).color(RokColor.textSecondary)
                Text(RBL($r('app.string.uploading')))
                  .fontSize(12)
                  .fontColor(RokColor.textSecondary)
              }
              .height(30)
              .padding({ left: 10, right: 10 })
              .backgroundColor(RokColor.glassBg)
              .borderRadius(15)
            }
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
        .transition(RokHarmonyEffects.inlineCardTransition())
      }

      // Official iOS / Android Floating Glass Composer Shell + Claude Code / Antigravity Context Ring Pill beside it.
      Row({ space: 6 }) {
        Row({ space: 6 }) {
        // 32x32 Attach Circle inside pill with genuine HarmonyOS ReplaceSymbolEffect (+ <-> x) & bindMenu
        Row() {
          SymbolGlyph(this.attachMenuShown ? $r('sys.symbol.xmark') : $r('sys.symbol.plus'))
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor([RokColor.textPrimary])
            .symbolEffect(new ReplaceSymbolEffect(EffectScope.WHOLE), true)
        }
        .width(32)
        .height(32)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(RokColor.inputBg)
        .borderRadius(16)
        .margin({ bottom: 2 })
        .clickEffect(RokHarmonyEffects.tactileLight())
        .bindMenu(this.buildAttachMenu(), {
          onAppear: () => {
            this.attachMenuShown = true;
          },
          onDisappear: () => {
            this.attachMenuShown = false;
          }
        })

        // Seamless Transparent Multiline Field
        TextArea({
          placeholder: this.dictating
            ? RBL($r('app.string.listening_tap_mic_to_finish'))
            : RBL($r('app.string.message')),
          text: this.draftText
        })
          .layoutWeight(1)
          .constraintSize({ minHeight: 36, maxHeight: 132 })
          .fontSize(16.5)
          .fontColor(RokColor.textPrimary)
          .placeholderColor(RokColor.textTertiary)
          .backgroundColor(Color.Transparent)
          .padding({ left: 6, right: 6, top: 7, bottom: 7 })
          .onChange((val: string) => {
            this.onDraftChanged(val);
          })
          .onFocus(() => this.onFocusChanged(true))
          .onBlur(() => this.onFocusChanged(false))

        // Expand Fullscreen Editor trigger when multiline or long text
        if (this.draftText.length >= 60 || this.draftText.includes('\n')) {
          Row() {
            RokIcon({ name: 'chevronUp', iconSize: 15, color: RokColor.textSecondary })
          }
          .width(28)
          .height(28)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(RokColor.inputBg)
          .borderRadius(14)
          .margin({ bottom: 4 })
          .clickEffect(RokHarmonyEffects.tactileLight())
          .transition(RokHarmonyEffects.inlineCardTransition())
          .onClick(() => {
            RokHarmonyEffects.hapticTap();
            this.fullscreenEditorOpen = true;
          })
        }

        // 32x32 Dictation Mic Circle inside pill
        Row() {
          if (this.transcribing) {
            LoadingProgress().width(16).height(16).color(RokColor.textSecondary)
          } else {
            RokIcon({
              name: 'mic',
              iconSize: 16,
              color: this.dictating ? '#FFFFFF' : RokColor.textPrimary
            })
          }
        }
        .width(32)
        .height(32)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(this.dictating ? RokColor.danger : RokColor.inputBg)
        .borderRadius(16)
        .margin({ bottom: 2 })
        .clickEffect(RokHarmonyEffects.tactileLight())
        .onClick(() => {
          void this.toggleDictation();
        })

        // 32x32 Send (↑) or Stop Circle inside pill
        if (this.agentRunning && !this.canSend()) {
          Row() {
            RokIcon({ name: 'stop', iconSize: 14, color: '#FFFFFF' })
          }
          .width(32)
          .height(32)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(RokColor.danger)
          .borderRadius(16)
          .margin({ bottom: 2 })
          .clickEffect(RokHarmonyEffects.tactileFirm())
          .onClick(() => {
            RokHarmonyEffects.hapticWarning();
            this.onStopAgent();
          })
        } else {
          Row() {
            RokIcon({
              name: 'send',
              iconSize: 16,
              color: this.canSend() ? RokColor.accentText : RokColor.textTertiary, weight: FontWeight.Bold
            })
          }
          .width(32)
          .height(32)
          .justifyContent(FlexAlign.Center)
          .backgroundColor(this.canSend() ? RokColor.accent : RokColor.inputBg)
          .borderRadius(16)
          .margin({ bottom: 2 })
          .enabled(this.canSend())
          .clickEffect(RokHarmonyEffects.tactileFirm())
          .onClick(() => {
            RokHarmonyEffects.hapticTap();
            this.onSend();
          })
        }
      }
      .alignItems(VerticalAlign.Bottom)
      .layoutWeight(1)
      .constraintSize({ minHeight: 46 })
      .padding({ left: 7, right: 7, top: 5, bottom: 5 })
      .backgroundColor(Color.Transparent)
      .backgroundEffect(RokHarmonyEffects.composerGlassEffect(this.isDark))
      .borderRadius(23)
      .border({ width: 0.6, color: RokColor.glassBorder })
      .shadow({ radius: 18, color: RokColor.glassShadow, offsetX: 0, offsetY: 4 })

        if (this.agentId.length > 0 && !this.isGroupAgent) {
          ContextRingPill({
            agentId: this.agentId,
            agentRunning: this.agentRunning,
            entryCount: this.entryCount,
            onOpenFullContext: () => this.onOpenContext()
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
      if (this.canUseCollaborationService()) {
        CollaborationServiceStateDialog({
          onState: (stateCode: number, bufferType: string, buffer: ArrayBuffer) => {
            this.handleCollaborationState(stateCode, bufferType, buffer);
          }
        })
      }
    }
    .width('100%')
    .padding({
      left: 12,
      right: 12,
      top: 4,
      bottom: this.ui.keyboardHeightVp > 0
        ? 8
        : Math.max(10, this.ui.avoidBottomVp + 6)
    })
    .backgroundColor(Color.Transparent)
    .bindContentCover(this.docScannerOpen, this.buildDocScannerCover(), {
      modalTransition: ModalTransition.DEFAULT,
      onDisappear: () => {
        this.docScannerOpen = false;
      }
    })
    .bindSheet(this.fullscreenEditorOpen, this.buildFullscreenEditorSheet(), {
      height: SheetSize.LARGE,
      dragBar: true,
      showClose: true,
      title: { title: RBL($r('app.string.u131_composer_fullscreen_title')) },
      preferType: SheetType.CENTER,
      backgroundColor: RokColor.bgPrimary,
      onDisappear: () => {
        this.fullscreenEditorOpen = false;
      }
    })
    .onDrop((event: DragEvent) => {
      this.handleUnifiedDrop(event);
    })
  }
}
