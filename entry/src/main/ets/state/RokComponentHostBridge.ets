import {
  AttachmentTextPreview,
  BoxHandoffView,
  RokAgentSummary,
  TranscriptAttachment,
  UserProfileData
} from '@rokbot/core';

export interface IRokAvatarHost {
  getAgents(): Array<RokAgentSummary>;
  getProfile(): UserProfileData;
  getAgentAvatarState(agentId: string): string;
  getAgentPokeStartSec(agentId: string): number;
  triggerAgentPoke(agentId: string, happyDurationMs?: number): void;
}

export interface IRokHandBackHost {
  boxHandoffs: Map<string, BoxHandoffView>;
  handBackBox(agentId: string): Promise<void>;
}

export interface IRokInlineWebHost {
  fetchCanvasOfflineHtml(canvasId: string): Promise<string>;
  readResolvedAttachmentTextPreview(agentId: string, attachment: TranscriptAttachment): Promise<AttachmentTextPreview>;
  tryOpenSettingsLink(rawUrl: string): boolean;
}

const DEFAULT_PROFILE: UserProfileData = {
  userName: 'RokBot User',
  hostName: 'RokBot Host',
  avatarStyle: 'chassis',
  avatarDataUrl: ''
};

class FallbackAvatarHost implements IRokAvatarHost {
  private readonly emptyAgents: Array<RokAgentSummary> = [];
  getAgents(): Array<RokAgentSummary> { return this.emptyAgents; }
  getProfile(): UserProfileData { return DEFAULT_PROFILE; }
  getAgentAvatarState(_agentId: string): string { return 'idle'; }
  getAgentPokeStartSec(_agentId: string): number { return -10.0; }
  triggerAgentPoke(_agentId: string, _happyDurationMs?: number): void {}
}

class FallbackHandBackHost implements IRokHandBackHost {
  readonly boxHandoffs: Map<string, BoxHandoffView> = new Map<string, BoxHandoffView>();
  async handBackBox(_agentId: string): Promise<void> {}
}

class FallbackInlineWebHost implements IRokInlineWebHost {
  async fetchCanvasOfflineHtml(_canvasId: string): Promise<string> { return ''; }
  async readResolvedAttachmentTextPreview(_agentId: string, _attachment: TranscriptAttachment): Promise<AttachmentTextPreview> {
    const empty: AttachmentTextPreview = {
      ok: false,
      kind: 'text',
      title: '',
      mimeType: '',
      text: '',
      sizeBytes: 0,
      truncated: false,
      error: 'Unavailable'
    };
    return empty;
  }
  tryOpenSettingsLink(_rawUrl: string): boolean { return false; }
}

let avatarHost: IRokAvatarHost = new FallbackAvatarHost();
let handBackHost: IRokHandBackHost = new FallbackHandBackHost();
let inlineWebHost: IRokInlineWebHost = new FallbackInlineWebHost();

export function registerRokComponentHosts(
  avatar: IRokAvatarHost,
  handBack: IRokHandBackHost,
  inlineWeb: IRokInlineWebHost
): void {
  avatarHost = avatar;
  handBackHost = handBack;
  inlineWebHost = inlineWeb;
}

export function getRokAvatarHost(): IRokAvatarHost {
  return avatarHost;
}

export function getRokHandBackHost(): IRokHandBackHost {
  return handBackHost;
}

export function getRokInlineWebHost(): IRokInlineWebHost {
  return inlineWebHost;
}
