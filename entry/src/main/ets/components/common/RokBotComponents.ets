// Reusable Bot Avatar, Bot Selector Pill, and Bot List Row components.
// Automatically resolves full RokAgentSummary avatar metadata (including group avatar clusters)
// via RokComponentHostBridge so every screen shows real bot avatars instead of plain text.
import { RokAgentSummary, UserProfileData } from '@rokbot/core';
import { getRokAvatarHost } from '../../state/RokComponentHostBridge';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokAvatar } from './RokAvatar';
import { RokIcon } from './RokIcon';
import { RokBadgeTone, RokStatusBadge } from './RokSurfaceKit';

export function resolveRosterAgent(agentId: string): RokAgentSummary | null {
  const id = agentId.trim();
  if (id.length === 0) {
    return null;
  }
  const agents = getRokAvatarHost().getAgents();
  for (let i = 0; i < agents.length; i++) {
    if (agents[i].id === id) {
      return agents[i];
    }
  }
  return null;
}

@ComponentV2({ freezeWhenInactive: true })
export struct RokBotAvatar {
  @Param agentId: string = '';
  @Param agent: RokAgentSummary | null = null;
  @Param fallbackName: string = '';
  @Param avatarSize: number = 32;
  @Param animate: boolean = false;
  @Param hideStatusBadge: boolean = true;
  @Param moodState: string = '';
  @Param runningOverride: boolean = false;
  @Param interactivePoke: boolean = false;

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  private resolvedAgent(): RokAgentSummary | null {
    void this.ui.agentsRev;
    if (this.agent !== null) {
      return this.agent;
    }
    return resolveRosterAgent(this.agentId);
  }

  private resolvedRoster(): Array<RokAgentSummary> {
    void this.ui.agentsRev;
    return getRokAvatarHost().getAgents();
  }

  private resolvedProfile(): UserProfileData {
    void this.ui.profileRev;
    return getRokAvatarHost().getProfile();
  }

  build() {
    RokAvatar({
      agentId: this.resolvedAgent() !== null ? this.resolvedAgent()!.id : this.agentId,
      moodState: this.moodState,
      interactivePoke: this.interactivePoke,
      name: this.resolvedAgent() !== null
        ? (this.resolvedAgent()!.name || this.fallbackName || 'Bot')
        : (this.fallbackName || 'Bot'),
      avatarDataUrl: this.resolvedAgent() !== null ? this.resolvedAgent()!.avatarDataUrl : '',
      avatarUrl: this.resolvedAgent() !== null ? this.resolvedAgent()!.avatarUrl : '',
      avatarColor: this.resolvedAgent() !== null ? this.resolvedAgent()!.avatarColor : '',
      avatarShape: this.resolvedAgent() !== null ? this.resolvedAgent()!.avatarShape : 'blob',
      isGroup: this.resolvedAgent() !== null ? this.resolvedAgent()!.isGroup : false,
      memberIds: this.resolvedAgent() !== null ? this.resolvedAgent()!.memberIds : [],
      rosterAgents: this.resolvedRoster(),
      userDisplayName: this.resolvedProfile().userName,
      userAvatarDataUrl: this.resolvedProfile().avatarDataUrl,
      running: this.runningOverride ||
        (this.resolvedAgent() !== null &&
          (this.resolvedAgent()!.running || this.resolvedAgent()!.backgroundRunning === true)),
      animate: this.animate,
      hideStatusBadge: this.hideStatusBadge,
      avatarSize: this.avatarSize
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct RokBotListRow {
  @Param agentId: string = '';
  @Param agent: RokAgentSummary | null = null;
  @Param name: string = '';
  @Param subtitle: string = '';
  @Param badgeText: string = '';
  @Param badgeTone: RokBadgeTone = 'neutral';
  @Param showChevron: boolean = true;
  @Param avatarSize: number = 40;
  @Param animateAvatar: boolean = false;
  @Param showStatusBadge: boolean = false;
  @Param showDivider: boolean = false;
  @Param clickable: boolean = true;
  @Event onTap: () => void = () => {};
  @BuilderParam trailing: () => void = this.noTrailing;

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();

  @Builder
  private noTrailing() {
  }

  private displayName(): string {
    void this.ui.agentsRev;
    if (this.name.trim().length > 0) {
      return this.name.trim();
    }
    const ag = this.agent !== null ? this.agent : resolveRosterAgent(this.agentId);
    if (ag !== null && ag.name.trim().length > 0) {
      return ag.name.trim();
    }
    return this.agentId.length > 0 ? this.agentId : 'Bot';
  }

  build() {
    Column() {
      Row({ space: 12 }) {
        RokBotAvatar({
          agentId: this.agentId,
          agent: this.agent,
          fallbackName: this.displayName(),
          avatarSize: this.avatarSize,
          animate: this.animateAvatar,
          hideStatusBadge: !this.showStatusBadge
        })

        Column({ space: 2 }) {
          Text(this.displayName())
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(RokColor.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .textAlign(TextAlign.Start)

          if (this.subtitle.length > 0) {
            Text(this.subtitle)
              .fontSize(12.5)
              .fontColor(RokColor.textSecondary)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .textAlign(TextAlign.Start)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.badgeText.length > 0) {
          RokStatusBadge({ text: this.badgeText, tone: this.badgeTone, compact: true })
        }

        this.trailing()

        if (this.showChevron) {
          RokIcon({ name: 'chevronRight', iconSize: 15, color: RokColor.textTertiary })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      .padding({ left: 14, right: 14, top: 11, bottom: 11 })
      .clickEffect(this.clickable ? RokHarmonyEffects.tactileLight() : null)
      .onClick(() => {
        if (this.clickable) {
          this.onTap();
        }
      })

      if (this.showDivider) {
        Divider()
          .color(RokColor.divider)
          .strokeWidth(0.6)
          .margin({ left: this.avatarSize + 26 })
      }
    }
    .width('100%')
  }
}
