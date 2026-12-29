import { common, ConfigurationConstant, UIExtensionContentSession } from '@kit.AbilityKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { getRokCore, RokAgentSummary, UserProfileData } from '@rokbot/core';
import { AppLockOverlay } from '../../features/privacy/AppLockOverlay';
import {
  getRokHandBackHost,
  getRokInlineWebHost,
  IRokAvatarHost,
  registerRokComponentHosts
} from '../../state/RokComponentHostBridge';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL, RokLocaleManager } from '../../theme/RokLocalize';
import { RokAvatar } from '../../components/common/RokAvatar';
import { normalizeAvatarStyle } from '../../components/common/RokBotAvatarData';
import { RokIcon } from '../../components/common/RokIcon';
import { SharedFileMeta } from './RokShareExtensionAbility';

class ShareExtensionAvatarHost implements IRokAvatarHost {
  private readonly getRosterFn: () => Array<RokAgentSummary>;
  private readonly getProfileFn: () => UserProfileData;

  constructor(getRosterFn: () => Array<RokAgentSummary>, getProfileFn: () => UserProfileData) {
    this.getRosterFn = getRosterFn;
    this.getProfileFn = getProfileFn;
  }

  getAgents(): Array<RokAgentSummary> { return this.getRosterFn(); }
  getProfile(): UserProfileData { return this.getProfileFn(); }
  getAgentAvatarState(_agentId: string): string { return 'idle'; }
  getAgentPokeStartSec(_agentId: string): number { return -10.0; }
  triggerAgentPoke(_agentId: string, _happyDurationMs?: number): void {}
}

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

async function copySharedFile(uri: string, tmp: string): Promise<void> {
  const src: fileIo.File = await fileIo.open(uri, fileIo.OpenMode.READ_ONLY);
  try {
    const dst: fileIo.File = await fileIo.open(tmp, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    try {
      await fileIo.copyFile(src.fd, dst.fd);
    } finally {
      await fileIo.close(dst);
    }
  } finally {
    await fileIo.close(src);
  }
}

@Entry
@ComponentV2
struct ShareTargetPage {
  @Local sharedItems: Array<SharedFileMeta> = [];
  @Local sharedText: string = '';

  @Local agents: Array<RokAgentSummary> = [];
  @Local selectedAgentId: string = '';
  @Local avatarStyle: string = 'chassis';
  @Local userProfile: UserProfileData = {
    userName: 'U',
    hostName: '',
    avatarStyle: 'chassis',
    avatarDataUrl: ''
  };
  @Local rosterRev: number = 0;
  @Local noteText: string = '';
  @Local sending: boolean = false;
  @Local statusMessage: string = '';
  @Local shareLocked: boolean = false;
  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  aboutToAppear(): void {
    registerRokComponentHosts(
      new ShareExtensionAvatarHost(
        (): Array<RokAgentSummary> => this.agents,
        (): UserProfileData => this.userProfile
      ),
      getRokHandBackHost(),
      getRokInlineWebHost()
    );
    const storage = this.getUIContext().getSharedLocalStorage();
    if (storage) {
      this.sharedItems = storage.get<Array<SharedFileMeta>>('sharedItems') ?? [];
      this.sharedText = storage.get<string>('sharedText') ?? '';
    }
    this.noteText = this.sharedText;
    void this.initShareTarget();
  }

  private hostContext(): common.ExtensionContext {
    return this.getUIContext().getHostContext() as common.ExtensionContext;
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
      const ctx = this.hostContext();
      const core = getRokCore();
      await core.initExtension(ctx);
      await core.refreshExtensionState(ctx);
      const settings = await core.loadAppSettings();
      const normalizedStyle = normalizeAvatarStyle(settings.avatarStyle);
      this.avatarStyle = normalizedStyle;
      this.userProfile = {
        userName: this.userProfile.userName,
        hostName: this.userProfile.hostName,
        avatarStyle: normalizedStyle,
        avatarDataUrl: this.userProfile.avatarDataUrl
      };
      this.ui.systemColorDark = ctx.config?.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      this.ui.themeMode = settings.themeMode;
      this.ui.avatarStyle = normalizedStyle;
      this.ui.appLanguage = settings.language;
      this.ui.recomputeEffectiveDark();
      RokLocaleManager.setLanguageMode(settings.language);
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
      const fetchedAgents = await core.listAgents();
      try {
        const prof = await core.getUserProfile();
        this.userProfile = {
          userName: prof.userName,
          hostName: prof.hostName,
          avatarStyle: this.avatarStyle,
          avatarDataUrl: prof.avatarDataUrl
        };
      } catch {
        // Keep fallback user monogram if profile RPC is unavailable
      }
      this.agents = fetchedAgents;
      this.rosterRev += 1;
      this.ui.agentsRev += 1;
      if (this.agents.length > 0 && this.selectedAgentId.length === 0) {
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
        try {
          await copySharedFile(item.uri, tmp);
          const up = await core.uploadAttachmentFile(tmp, name, mime);
          if (up.ok && up.path.length > 0) {
            paths.push(up.path);
            names.push(up.name);
          }
        } finally {
          try { await fileIo.unlink(tmp); } catch {}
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
                  avatarUrl: ri.item.avatarUrl,
                  styleOverride: this.avatarStyle,
                  isGroup: ri.item.isGroup,
                  memberIds: ri.item.memberIds,
                  rosterAgents: this.agents,
                  userDisplayName: this.userProfile.userName || this.userProfile.hostName,
                  userAvatarDataUrl: this.userProfile.avatarDataUrl,
                  hideStatusBadge: true,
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
          .key((ag: RokAgentSummary) => ag.id + ':' + this.avatarStyle + ':' + String(this.rosterRev) + ':' + (this.ui.effectiveDark ? 'd' : 'l'))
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
