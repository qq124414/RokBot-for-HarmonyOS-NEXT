import { common, UIExtensionContentSession } from '@kit.AbilityKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { getRokCore, RokAgentSummary } from '@rokbot/core';
import { AppLockOverlay } from '../../features/privacy/AppLockOverlay';
import { RBL } from '../../theme/RokLocalize';
import { RokAvatar } from '../../components/common/RokAvatar';
import { RokIcon } from '../../components/common/RokIcon';
import { SharedFileMeta } from './RokShareExtensionAbility';

function resolveSharedFileName(item: SharedFileMeta, index: number): string {
  try {
    const parsed = new fileUri.FileUri(item.uri);
    if (parsed.name && parsed.name.length > 0) {
      return parsed.name;
    }
  } catch {}
  if (item.title.trim().length > 0) {
    return item.title.trim();
  }
  return 'shared_' + String(index + 1);
}

function resolveSharedMimeType(item: SharedFileMeta, fileName: string): string {
  let utdId = item.utd;
  if (utdId.length === 0) {
    const dot = fileName.lastIndexOf('.');
    if (dot >= 0) {
      try {
        utdId = uniformTypeDescriptor.getUniformDataTypeByFilenameExtension(fileName.substring(dot).toLowerCase()) ?? '';
      } catch {}
    }
  }
  if (utdId.length > 0) {
    try {
      const desc = uniformTypeDescriptor.getTypeDescriptor(utdId);
      if (desc && desc.mimeTypes && desc.mimeTypes.length > 0 && desc.mimeTypes[0].length > 0) {
        return desc.mimeTypes[0];
      }
    } catch {}
  }
  return 'application/octet-stream';
}

@Entry
@ComponentV2
struct ShareTargetPage {
  @Local sharedItems: Array<SharedFileMeta> = [];
  @Local sharedText: string = '';

  @Local agents: Array<RokAgentSummary> = [];
  @Local selectedAgentId: string = '';
  @Local noteText: string = '';
  @Local sending: boolean = false;
  @Local statusMessage: string = '';
  @Local shareLocked: boolean = false;

  aboutToAppear(): void {
    const storage = this.getUIContext().getSharedLocalStorage();
    if (storage) {
      this.sharedItems = storage.get<Array<SharedFileMeta>>('sharedItems') ?? [];
      this.sharedText = storage.get<string>('sharedText') ?? '';
    }
    this.noteText = this.sharedText;
    void this.initShareTarget();
  }

  private hostContext(): common.Context {
    return this.getUIContext().getHostContext() as common.Context;
  }

  private closeExtension(): void {
    const storage = this.getUIContext().getSharedLocalStorage();
    const sess = storage?.get<UIExtensionContentSession>('shareSession');
    if (sess) {
      void sess.terminateSelf();
    }
  }

  private async initShareTarget(): Promise<void> {
    try {
      const core = getRokCore();
      await core.initExtension(this.hostContext());
      const settings = await core.loadAppSettings();
      if (settings.biometricLockEnabled && !this.shareLocked) {
        this.shareLocked = true;
        return;
      }
      await this.loadShareRoster();
    } catch {
      this.statusMessage = RBL($r('app.string.connect_to_your_host_in_rokbot_first'));
    }
  }

  private async loadShareRoster(): Promise<void> {
    try {
      const core = getRokCore();
      await core.ensureTransportReady();
      this.agents = await core.listAgents();
      if (this.agents.length > 0) {
        this.selectedAgentId = this.agents[0].id;
      }
    } catch {
      this.statusMessage = RBL($r('app.string.connect_to_your_host_in_rokbot_first'));
    }
  }

  private async dispatchShare(): Promise<void> {
    if (this.sending || this.selectedAgentId.length === 0) {
      return;
    }
    this.sending = true;
    try {
      const ctx = this.hostContext();
      const core = getRokCore();
      const paths: Array<string> = [];
      const names: Array<string> = [];

      for (let i = 0; i < this.sharedItems.length; i++) {
        const item = this.sharedItems[i];
        const name = resolveSharedFileName(item, i);
        const mime = resolveSharedMimeType(item, name);
        const tmp = ctx.cacheDir + '/share_' + String(Date.now()) + '_' + String(i);
        const src = fileIo.openSync(item.uri, fileIo.OpenMode.READ_ONLY);
        const dst = fileIo.openSync(tmp, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
        try {
          await fileIo.copyFile(src.fd, dst.fd);
        } finally {
          fileIo.closeSync(src);
          fileIo.closeSync(dst);
        }
        try {
          const up = await core.uploadAttachmentFile(tmp, name, mime);
          if (up.ok && up.path.length > 0) {
            paths.push(up.path);
            names.push(up.name);
          }
        } finally {
          try { fileIo.unlinkSync(tmp); } catch {}
        }
      }

      const ok = await core.sendQuickIntentMessage(this.selectedAgentId, this.noteText.trim(), paths, names);
      if (ok) {
        this.closeExtension();
        return;
      }
      this.statusMessage = RBL($r('app.string.failed_to_send_shared_item'));
    } catch (err) {
      this.statusMessage = (err as Error).message || RBL($r('app.string.could_not_read_shared_item'));
    }
    this.sending = false;
  }

  build() {
    if (this.shareLocked) {
      AppLockOverlay({
        onUnlocked: () => {
          this.shareLocked = false;
          void this.loadShareRoster();
        }
      })
    } else {
    Column({ space: 14 }) {
      Row() {
        Text(RBL($r('app.string.share_to_rokbot')))
          .fontSize(19)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.rok_text_primary'))
          .layoutWeight(1)
        Button({ type: ButtonType.Circle }) {
          RokIcon({ name: 'close', iconSize: 18, color: '#6E6E73' })
        }
        .width(32)
        .height(32)
        .backgroundColor($r('app.color.rok_input_bg'))
        .onClick(() => this.closeExtension())
      }
      .width('100%')

      if (this.sharedItems.length > 0) {
        Text(RBL($r('app.string.attached_items')) + String(this.sharedItems.length))
          .fontSize(12)
          .fontColor($r('app.color.rok_text_secondary'))
          .width('100%')
      }

      TextArea({
        placeholder: RBL($r('app.string.add_a_prompt_or_note')),
        text: this.noteText
      })
        .height(72)
        .fontSize(14)
        .fontColor($r('app.color.rok_text_primary'))
        .placeholderColor($r('app.color.rok_text_tertiary'))
        .backgroundColor($r('app.color.rok_input_bg'))
        .borderRadius(12)
        .onChange((v: string) => { this.noteText = v; })

      List({ space: 6 }) {
        Repeat<RokAgentSummary>(this.agents)
          .each((ri: RepeatItem<RokAgentSummary>) => {
            ListItem() {
              Row({ space: 10 }) {
                RokAvatar({
                  agentId: ri.item.id,
                  name: ri.item.name,
                  avatarColor: ri.item.avatarColor,
                  avatarShape: ri.item.avatarShape,
                  avatarDataUrl: ri.item.avatarDataUrl,
                  isGroup: ri.item.isGroup,
                  memberIds: ri.item.memberIds,
                  avatarSize: 36
                })
                Text(ri.item.name)
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.rok_text_primary'))
                  .layoutWeight(1)
                Radio({ value: ri.item.id, group: 'shareTargetBotGroup' })
                  .checked(this.selectedAgentId === ri.item.id)
                  .hitTestBehavior(HitTestMode.None)
              }
              .width('100%')
              .padding(10)
              .backgroundColor(this.selectedAgentId === ri.item.id ? $r('app.color.rok_accent_soft') : $r('app.color.rok_card_bg'))
              .borderRadius(14)
              .border({ width: 0.8, color: $r('app.color.rok_card_border') })
              .onClick(() => { this.selectedAgentId = ri.item.id; })
            }
          })
          .key((ag: RokAgentSummary) => ag.id)
          .virtualScroll({
            totalCount: this.agents.length,
            reusable: true,
            memoryOptimizationStrategy: RepeatMemOptStrategy.ENABLE_AUTO_CACHE_OPTIMIZATION
          })
      }
      .cachedCount(8)
      .width('100%')
      .layoutWeight(1)

      if (this.statusMessage.length > 0) {
        Text(this.statusMessage)
          .fontSize(12)
          .fontColor($r('app.color.rok_danger'))
      }

      Button(this.sending ? RBL($r('app.string.sending_2')) : RBL($r('app.string.send_to_bot')))
        .width('100%')
        .height(44)
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.rok_accent_text'))
        .backgroundColor($r('app.color.rok_accent'))
        .borderRadius(14)
        .enabled(!this.sending && this.selectedAgentId.length > 0)
        .onClick(() => { void this.dispatchShare(); })
    }
    .width('100%')
    .height('100%')
    .padding(20)
    .backgroundColor($r('app.color.rok_bg_primary'))
    }
  }
}
