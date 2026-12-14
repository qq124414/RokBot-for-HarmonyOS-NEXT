import { displaySync } from '@kit.ArkGraphics2D';
import { isLocalBundleFileUri, RokAgentSummary } from '@rokbot/core';
import { getRokAvatarHost } from '../../state/RokComponentHostBridge';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokTheme } from '../../theme/RokTheme';
import {
  buildBotPalette,
  colorWithAlpha,
  normalizeAvatarStyle,
  resolveBotColorHex,
  RokBotPalette,
  traceBotShape
} from './RokBotAvatarData';
import { RokCachedImage } from './RokCachedImage';
import { RokIcon } from './RokIcon';

export function normalizeAvatarMoodState(rawState: string): string {
  const s = rawState.trim().toLowerCase();
  if (s === 'sleeping' || s === 'sleep' || s === 'asleep') {
    return 'sleeping';
  }
  if (
    s === 'happy' ||
    s === 'excited' ||
    s === 'laughing' ||
    s === 'proud' ||
    s === 'finished' ||
    s === 'playful' ||
    s === 'celebrating' ||
    s === 'success'
  ) {
    return 'happy';
  }
  if (s === 'failed' || s === 'error') {
    return 'error';
  }
  if (
    s === 'waiting' ||
    s === 'blocked' ||
    s === 'attention' ||
    s === 'alert' ||
    s === 'needs-attention' ||
    s === 'approval'
  ) {
    return 'waiting';
  }
  if (
    s === 'working' ||
    s === 'coding' ||
    s === 'running' ||
    s === 'computing' ||
    s === 'controlling' ||
    s === 'streaming' ||
    s === 'talking' ||
    s === 'speaking' ||
    s === 'active' ||
    s === 'executing'
  ) {
    return 'working';
  }
  if (
    s === 'thinking' ||
    s === 'searching' ||
    s === 'reading' ||
    s === 'listening' ||
    s === 'curious' ||
    s === 'waking' ||
    s === 'loading' ||
    s === 'connecting' ||
    s === 'planning'
  ) {
    return 'thinking';
  }
  return 'idle';
}

function avatarSignalColor(state: string, pal: RokBotPalette): string {
  if (state === 'error') {
    return '#F87171';
  }
  if (state === 'waiting') {
    return '#FBBF24';
  }
  if (state === 'happy') {
    return '#4ADE80';
  }
  if (state === 'sleeping') {
    return 'rgba(255,255,255,0.35)';
  }
  if (state === 'working') {
    return '#38BDF8';
  }
  return pal.accent;
}

interface RokAvatarTickObserver {
  onAvatarFrame: (timeSec: number) => void;
  isActivelyBursting: (timeSec: number) => boolean;
}

interface RokAvatarPokeFrame {
  angle: number;
  bounce: number;
}

interface GroupAvatarSlot {
  key: string;
  isUser: boolean;
  agentId: string;
  name: string;
  avatarDataUrl: string;
  avatarUrl: string;
  avatarColor: string;
  avatarShape: string;
  x: number;
  y: number;
  size: number;
}

interface GroupClusterLayout {
  x: number;
  y: number;
  size: number;
}

// Mirrors the original project's stacked group avatar coordinates (2 -> 2/3 diagonal,
// 3 -> 5/9 triangle, 4 -> 5/9 2x2 overlapping cluster) inside a `frame x frame` box.
function computeGroupClusterLayout(count: number, frame: number): Array<GroupClusterLayout> {
  if (count <= 1) {
    return [{ x: 0, y: 0, size: frame }];
  }
  if (count === 2) {
    const s = (frame * 2.0) / 3.0;
    const r = frame - s;
    return [
      { x: 0, y: 0, size: s },
      { x: r, y: r, size: s }
    ];
  }
  if (count === 3) {
    const s = (frame * 5.0) / 9.0;
    const r = frame - s;
    return [
      { x: r / 2.0, y: 0, size: s },
      { x: 0, y: r, size: s },
      { x: r, y: r, size: s }
    ];
  }
  const s = (frame * 5.0) / 9.0;
  const r = frame - s;
  return [
    { x: 0, y: 0, size: s },
    { x: r, y: 0, size: s },
    { x: 0, y: r, size: s },
    { x: r, y: r, size: s }
  ];
}

class RokAvatarVSyncTicker {
  private static instance: RokAvatarVSyncTicker | null = null;

  static getInstance(): RokAvatarVSyncTicker {
    if (RokAvatarVSyncTicker.instance === null) {
      RokAvatarVSyncTicker.instance = new RokAvatarVSyncTicker();
    }
    return RokAvatarVSyncTicker.instance;
  }

  private sync: displaySync.DisplaySync | null = null;
  private running: boolean = false;
  private highRateActive: boolean = true;
  private inForeground: boolean = true;
  private observers: Array<RokAvatarTickObserver> = [];

  private readonly handleFrame = (info: displaySync.IntervalInfo): void => {
    if (this.observers.length === 0 || !this.inForeground) {
      this.syncEngineState();
      return;
    }
    const timeSec = Date.now() / 1000.0;
    const snapshot: Array<RokAvatarTickObserver> = [];
    for (let i = 0; i < this.observers.length; i++) {
      snapshot.push(this.observers[i]);
    }
    let anyBurst = false;
    for (let i = 0; i < snapshot.length; i++) {
      try {
        if (snapshot[i].isActivelyBursting(timeSec)) {
          anyBurst = true;
        }
        snapshot[i].onAvatarFrame(timeSec);
      } catch {
        // Ignore transient canvas teardown errors
      }
    }
    this.updateFrameRateTier(anyBurst);
  };

  private updateFrameRateTier(burst: boolean): void {
    if (this.sync === null || this.highRateActive === burst) {
      return;
    }
    this.highRateActive = burst;
    try {
      const range: ExpectedFrameRateRange = burst
        ? { min: 24, max: 60, expected: 30 }
        : { min: 10, max: 15, expected: 12 };
      this.sync.setExpectedFrameRateRange(range);
    } catch {}
  }

  setForeground(fg: boolean): void {
    if (this.inForeground === fg) {
      return;
    }
    this.inForeground = fg;
    this.syncEngineState();
  }

  register(obs: RokAvatarTickObserver): void {
    for (let i = 0; i < this.observers.length; i++) {
      if (this.observers[i] === obs) {
        this.syncEngineState();
        return;
      }
    }
    this.observers.push(obs);
    this.syncEngineState();
  }

  unregister(obs: RokAvatarTickObserver): void {
    const next: Array<RokAvatarTickObserver> = [];
    for (let i = 0; i < this.observers.length; i++) {
      if (this.observers[i] !== obs) {
        next.push(this.observers[i]);
      }
    }
    this.observers = next;
    this.syncEngineState();
  }

  private syncEngineState(): void {
    this.inForeground = RokUiStateV2.connect().appInForeground;
    const shouldRun = this.inForeground && this.observers.length > 0;
    if (shouldRun && !this.running) {
      try {
        if (this.sync === null) {
          this.sync = displaySync.create();
          const range: ExpectedFrameRateRange = {
            min: 20,
            max: 30,
            expected: 30
          };
          this.sync.setExpectedFrameRateRange(range);
          this.sync.on('frame', this.handleFrame);
        }
        this.sync.start();
        this.running = true;
      } catch {
        this.running = false;
      }
    } else if (!shouldRun && this.running) {
      try {
        if (this.sync !== null) {
          this.sync.stop();
        }
      } catch {}
      this.running = false;
    }
  }
}

function drawRoundedRectPath(
  ctx: CanvasRenderingContext2D,
  x: number,
  y: number,
  w: number,
  h: number,
  r: number
): void {
  const rad = Math.max(0, Math.min(r, w / 2.0, h / 2.0));
  ctx.beginPath();
  ctx.roundRect(x, y, w, h, rad);
}

function drawTiltedCapsule(
  ctx: CanvasRenderingContext2D,
  cx: number,
  cy: number,
  w: number,
  h: number,
  deg: number,
  scaleY: number,
  fillColor: string
): void {
  ctx.save();
  ctx.translate(cx, cy);
  ctx.rotate((deg * Math.PI) / 180.0);
  ctx.scale(1.0, Math.max(0.08, scaleY));
  ctx.fillStyle = fillColor;
  drawRoundedRectPath(ctx, -w / 2.0, -h / 2.0, w, h, w / 2.0);
  ctx.fill();
  ctx.restore();
}

function drawShapeBody(
  ctx: CanvasRenderingContext2D,
  shape: string,
  pal: RokBotPalette,
  isDark: boolean,
  strokeWidth: number = 2.4
): void {
  const grad = ctx.createLinearGradient(0, 8, 0, 92);
  grad.addColorStop(0.0, pal.top);
  grad.addColorStop(0.55, pal.mid);
  grad.addColorStop(1.0, pal.bot);
  ctx.fillStyle = grad;
  traceBotShape(ctx, shape);
  ctx.fill();

  ctx.save();
  traceBotShape(ctx, shape);
  ctx.clip();
  ctx.strokeStyle = isDark ? 'rgba(255,255,255,0.22)' : 'rgba(15,23,42,0.18)';
  ctx.lineWidth = strokeWidth;
  ctx.lineJoin = 'round';
  traceBotShape(ctx, shape);
  ctx.stroke();
  ctx.restore();
}

@ComponentV2({ freezeWhenInactive: true })
export struct RokAvatar {
  @Param agentId: string = '';
  @Param moodState: string = '';
  @Param interactivePoke: boolean = false;
  @Param name: string = 'R';
  @Param avatarDataUrl: string = '';
  @Param avatarUrl: string = '';
  @Param avatarColor: string = '';
  @Param avatarShape: string = 'blob';
  @Param styleOverride: string = '';
  @Param isGroup: boolean = false;
  @Param memberIds: Array<string> = [];
  @Param rosterAgents: Array<RokAgentSummary> = [];
  @Param userDisplayName: string = '';
  @Param userAvatarDataUrl: string = '';
  @Param isUser: boolean = false;
  @Param running: boolean = false;
  @Param animate: boolean = true;
  @Param selectedRing: boolean = false;
  @Param ringColor: string = '#141414';
  @Param shapeOnly: boolean = false;
  @Param avatarSize: number = 40;
  @Param hideStatusBadge: boolean = false;
  @Param voiceLevel: number = 0;

  @Local ui: RokUiStateV2 = RokUiStateV2.connect();

  private readonly settings: RenderingContextSettings = new RenderingContextSettings(true);
  private readonly ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private canvasReady: boolean = false;
  private isVisibleOnScreen: boolean = true;
  private nextBlinkAt: number = 0;
  private lastIdleDrawSec: number = 0;
  private lastPhysicsSec: number = 0;
  private animPhase: number = 0.0;
  private poseInitialized: boolean = false;
  private curFreq: number = 2.2;
  private curBobNorm: number = 0.01;
  private curTiltAmp: number = 0.0;
  private curBreathAmp: number = 0.018;
  private curLeftDeg: number = -28.0;
  private curRightDeg: number = -28.0;
  private curEyeSy: number = 1.0;
  private curThoughtAlpha: number = 0.0;
  private curArcAlpha: number = 0.0;
  private curWaitAlpha: number = 0.0;
  private curVoiceLevel: number = 0.0;
  private lastTrackedMood: string = '';
  private moodTransitionLeftSec: number = 0.0;

  private gazeX: number = 0.0;
  private gazeY: number = 0.0;
  private targetGazeX: number = 0.0;
  private targetGazeY: number = 0.0;
  private nextGazeShiftAt: number = 0.0;
  private localPokeStartSec: number = -10.0;
  private localHappyUntilSec: number = 0.0;

  private readonly frameObserver: RokAvatarTickObserver = {
    isActivelyBursting: (timeSec: number): boolean => {
      if (!this.isVisibleOnScreen || !this.canvasReady) {
        return false;
      }
      const effState = this.resolveEffectiveState(timeSec);
      return (effState !== 'idle' && effState !== 'sleeping') ||
        this.voiceLevel > 0.015 ||
        this.curVoiceLevel > 0.01 ||
        this.moodTransitionLeftSec > 0.01 ||
        (timeSec - this.localPokeStartSec < 1.2) ||
        (this.nextBlinkAt > 0 && timeSec >= this.nextBlinkAt - 0.12 && timeSec <= this.nextBlinkAt + 0.25);
    },
    onAvatarFrame: (timeSec: number): void => {
      if (!this.isVisibleOnScreen || !this.canvasReady) {
        return;
      }
      // Adaptive throttle: active moods/blinks/pokes animate at full 30fps; calm idle animates at ~12fps with LTPO hardware downshift
      const isBursting = this.frameObserver.isActivelyBursting(timeSec);
      if (!isBursting && (timeSec - this.lastIdleDrawSec) < 0.080) {
        return;
      }
      this.lastIdleDrawSec = timeSec;
      this.drawBotCanvas(timeSec);
    }
  };

  aboutToDisappear(): void {
    this.canvasReady = false;
    this.isVisibleOnScreen = false;
    RokAvatarVSyncTicker.getInstance().unregister(this.frameObserver);
  }

  @Monitor('ui.appInForeground')
  onForegroundChanged(): void {
    RokAvatarVSyncTicker.getInstance().setForeground(this.ui.appInForeground);
    this.syncTickerSubscription();
    if (this.ui.appInForeground && this.isVisibleOnScreen && this.canvasReady && this.usesProceduralBotCanvas()) {
      this.drawBotCanvas(Date.now() / 1000.0);
    }
  }

  @Monitor(
    'agentId', 'moodState', 'name', 'avatarDataUrl', 'avatarUrl', 'avatarColor',
    'avatarShape', 'styleOverride', 'isGroup', 'memberIds', 'rosterAgents', 'userDisplayName',
    'userAvatarDataUrl', 'isUser', 'running', 'animate',
    'selectedRing', 'ringColor', 'shapeOnly', 'avatarSize', 'hideStatusBadge', 'voiceLevel',
    'ui.avatarStyle', 'ui.avatarMoodRev', 'ui.effectiveDark'
  )
  onPropsChanged(): void {
    this.syncTickerSubscription();
    if (this.canvasReady && this.usesProceduralBotCanvas()) {
      this.drawBotCanvas(Date.now() / 1000.0);
    }
  }

  private handleInteractivePoke(): void {
    RokHarmonyEffects.hapticTap();
    const nowSec = Date.now() / 1000.0;
    this.localPokeStartSec = nowSec;
    this.localHappyUntilSec = nowSec + 2.6;
    if (this.agentId.length > 0) {
      getRokAvatarHost().triggerAgentPoke(this.agentId, 2600);
    }
    if (this.canvasReady && this.usesProceduralBotCanvas()) {
      this.drawBotCanvas(nowSec);
    }
  }

  private shouldAnimateLive(): boolean {
    return this.canvasReady && this.isVisibleOnScreen && this.animate && !this.shapeOnly && this.usesProceduralBotCanvas();
  }

  private syncTickerSubscription(): void {
    if (this.shouldAnimateLive()) {
      RokAvatarVSyncTicker.getInstance().register(this.frameObserver);
    } else {
      RokAvatarVSyncTicker.getInstance().unregister(this.frameObserver);
    }
  }

  private phaseOffsetSec(): number {
    const seed = this.agentId + '|' + this.name + '|' + this.avatarShape + '|' + this.avatarColor;
    let hash = 0;
    for (let i = 0; i < seed.length; i++) {
      hash = ((hash * 31) + seed.charCodeAt(i)) & 0x7fffffff;
    }
    return (hash % 180) / 100.0;
  }

  private resolveEffectiveState(nowSec: number): string {
    const _rev = this.ui.avatarMoodRev;
    if (_rev < 0) {
      return 'idle';
    }
    if (this.localHappyUntilSec > nowSec) {
      return 'happy';
    }
    if (this.moodState.trim().length > 0) {
      return normalizeAvatarMoodState(this.moodState);
    }
    if (this.agentId.length > 0) {
      const storeRaw = getRokAvatarHost().getAgentAvatarState(this.agentId);
      return normalizeAvatarMoodState(storeRaw);
    }
    if (this.running) {
      return 'working';
    }
    return 'idle';
  }

  private statusBadgeColor(): string {
    const _styleDep = this.ui.avatarStyle;
    const _moodDep = this.ui.avatarMoodRev;
    if (_styleDep.length < 0 || _moodDep < 0) {
      return '';
    }
    if (this.hideStatusBadge || this.isUser || this.shapeOnly || this.avatarSize < 26) {
      return '';
    }
    const state = this.resolveEffectiveState(Date.now() / 1000.0);
    if (state === 'error') {
      return '#EF4444';
    }
    if (state === 'waiting') {
      return '#F59E0B';
    }
    if (state === 'working') {
      return '#0EA5E9';
    }
    if (state === 'thinking') {
      return '#16A34A';
    }
    if (state === 'happy' && this.agentId.length > 0) {
      return '#22C55E';
    }
    if (this.running) {
      return '#16A34A';
    }
    return '';
  }

  private computeBlink(nowSec: number, state: string): number {
    if (!this.animate || nowSec <= 0 || state === 'sleeping' || state === 'happy') {
      return 0.0;
    }
    if (this.nextBlinkAt <= 0 || nowSec + 10.0 < this.nextBlinkAt) {
      this.nextBlinkAt = nowSec + 1.0 + Math.random() * 2.4;
      return 0.0;
    }
    if (nowSec >= this.nextBlinkAt) {
      const dt = nowSec - this.nextBlinkAt;
      if (dt < 0.16) {
        return Math.sin((dt / 0.16) * Math.PI);
      }
      this.nextBlinkAt = nowSec + 2.5 + Math.random() * 2.4;
    }
    return 0.0;
  }

  private stepAutonomousGaze(nowSec: number, t: number, state: string): void {
    if (!this.animate) {
      this.gazeX = 0.0;
      this.gazeY = 0.0;
      return;
    }
    let desiredX = 0.0;
    let desiredY = 0.0;
    if (state === 'idle') {
      if (this.nextGazeShiftAt <= 0 || nowSec >= this.nextGazeShiftAt) {
        const roll = Math.random();
        if (roll < 0.48) {
          this.targetGazeX = 0.0;
          this.targetGazeY = 0.0;
        } else {
          this.targetGazeX = (Math.random() - 0.5) * 1.15;
          this.targetGazeY = (Math.random() - 0.52) * 0.72;
        }
        this.nextGazeShiftAt = nowSec + 2.0 + Math.random() * 2.6;
      }
      desiredX = this.targetGazeX;
      desiredY = this.targetGazeY;
    } else if (state === 'waiting') {
      desiredX = Math.sin(t * 2.2) * 0.22;
      desiredY = -0.22;
    } else if (state === 'error') {
      desiredX = Math.sin(t * 16.0) * 0.36;
      desiredY = -0.10;
    } else if (state === 'working') {
      desiredX = Math.sin(t * 5.2) * 0.24;
      desiredY = Math.cos(t * 3.8) * 0.12;
    } else if (state === 'happy') {
      desiredX = Math.sin(t * 3.4) * 0.18;
      desiredY = -0.16;
    } else if (state === 'sleeping') {
      desiredX = 0.0;
      desiredY = 0.14;
    }
    this.gazeX += (desiredX - this.gazeX) * 0.18;
    this.gazeY += (desiredY - this.gazeY) * 0.18;
  }

  private computePokeFrame(nowSec: number): RokAvatarPokeFrame {
    const storePokeSec = this.agentId.length > 0
      ? getRokAvatarHost().getAgentPokeStartSec(this.agentId)
      : -10.0;
    const pokeStart = Math.max(this.localPokeStartSec, storePokeSec);
    if (!this.animate || pokeStart <= 0) {
      return { angle: 0.0, bounce: 0.0 };
    }
    const dt = nowSec - pokeStart;
    if (dt >= 0.0 && dt < 0.65) {
      const pr = dt / 0.65;
      const inv = 1.0 - pr;
      const ease = 1.0 - inv * inv * inv;
      return {
        angle: ease * Math.PI * 2.0,
        bounce: Math.sin(pr * Math.PI) * (1.0 - pr)
      };
    }
    return { angle: 0.0, bounce: 0.0 };
  }

  private effectiveDark(): boolean {
    return this.ui.effectiveDark;
  }

  private effectiveStyle(): string {
    if (this.styleOverride.length > 0) {
      return normalizeAvatarStyle(this.styleOverride);
    }
    return normalizeAvatarStyle(this.ui.avatarStyle);
  }

  private hasCustomImage(): boolean {
    if (this.avatarDataUrl.startsWith('data:image/') || isLocalBundleFileUri(this.avatarDataUrl)) {
      return true;
    }
    if (this.avatarUrl.startsWith('http://') || this.avatarUrl.startsWith('https://')) {
      return true;
    }
    return false;
  }

  private imageSource(): string {
    return this.avatarDataUrl.length > 0 ? this.avatarDataUrl : this.avatarUrl;
  }

  private usesProceduralBotCanvas(): boolean {
    return !this.isUser && !this.isGroup && !this.hasCustomImage();
  }

  private initialText(): string {
    const trimmed = this.name.trim();
    if (trimmed.length === 0) {
      return 'R';
    }
    return trimmed.substring(0, 1).toUpperCase();
  }

  private userMonogramColor(): string {
    return RokTheme.pickAvatarColor(this.name || 'RokBot User', this.avatarColor);
  }

  private drawSelectionOutline(c: CanvasRenderingContext2D, shape: string, s: number): void {
    const inner = s * 0.84;
    const offset = (s - inner) / 2.0;
    c.save();
    c.translate(offset, offset);
    c.scale(inner / 100.0, inner / 100.0);
    c.strokeStyle = this.ringColor;
    c.lineWidth = 5.2;
    c.lineJoin = 'round';
    traceBotShape(c, shape);
    c.stroke();
    c.restore();
  }

  private stepSmoothAvatarPose(nowSec: number, state: string, blink: number): void {
    const clampedVoice = Math.max(0.0, Math.min(1.0, this.voiceLevel));
    if (state !== this.lastTrackedMood) {
      if (this.lastTrackedMood.length > 0) {
        this.moodTransitionLeftSec = 0.42;
      }
      this.lastTrackedMood = state;
    }
    let dt = this.lastPhysicsSec > 0 ? (nowSec - this.lastPhysicsSec) : 0.016;
    if (dt < 0.0 || dt > 0.25) {
      dt = 0.016;
    }
    this.lastPhysicsSec = nowSec;
    if (this.moodTransitionLeftSec > 0) {
      this.moodTransitionLeftSec = Math.max(0.0, this.moodTransitionLeftSec - dt);
    }

    let targetFreq = 2.2;
    let targetBob = 0.010;
    let targetTilt = 0.0;
    let targetBreath = 0.018;
    let targetLeftDeg = -28.0;
    let targetRightDeg = -28.0;
    let targetEyeSy = Math.max(0.08, 1.0 - blink);
    let targetThought = 0.0;
    let targetArc = 0.0;
    let targetWait = 0.0;

    if (state === 'sleeping') {
      targetFreq = 1.25;
      targetBob = 0.006;
      targetBreath = 0.012;
      targetEyeSy = 0.14;
    } else if (state === 'happy') {
      targetFreq = 4.8;
      targetBob = 0.032;
      targetBreath = 0.024;
      targetEyeSy = 0.88;
    } else if (state === 'thinking') {
      targetFreq = 2.8;
      targetBob = 0.014;
      targetTilt = 0.044;
      targetBreath = 0.020;
      targetLeftDeg = -24.0;
      targetRightDeg = -24.0;
      targetEyeSy = 0.60 + Math.sin(this.animPhase * 1.4) * 0.10;
      targetThought = 1.0;
    } else if (state === 'working') {
      targetFreq = 4.6 + clampedVoice * 1.4;
      targetBob = 0.018 + clampedVoice * 0.014;
      targetTilt = 0.028;
      targetBreath = 0.022 + clampedVoice * 0.045;
      targetLeftDeg = -25.0;
      targetRightDeg = -30.0;
      targetEyeSy = Math.max(0.14, (0.86 + clampedVoice * 0.22) - blink * 0.65);
      targetArc = 1.0;
    } else if (state === 'waiting') {
      targetFreq = 3.0;
      targetBob = 0.010;
      targetTilt = 0.018;
      targetLeftDeg = -28.0;
      targetRightDeg = -28.0;
      targetEyeSy = 1.08 + Math.sin(this.animPhase * 1.3) * 0.06;
      targetWait = 1.0;
    } else if (state === 'error') {
      targetFreq = 10.0;
      targetBob = 0.008;
      targetTilt = 0.038;
      targetEyeSy = 1.0;
    } else {
      targetFreq = 2.2 + clampedVoice * 1.6;
      targetBob = 0.009 + clampedVoice * 0.012;
      targetBreath = 0.018 + clampedVoice * 0.048;
      targetEyeSy = Math.max(0.08, (1.0 + clampedVoice * 0.12) - blink);
    }

    if (!this.animate || !this.poseInitialized) {
      this.poseInitialized = true;
      this.curFreq = targetFreq;
      this.curBobNorm = targetBob;
      this.curTiltAmp = targetTilt;
      this.curBreathAmp = targetBreath;
      this.curLeftDeg = targetLeftDeg;
      this.curRightDeg = targetRightDeg;
      this.curEyeSy = targetEyeSy;
      this.curThoughtAlpha = targetThought;
      this.curArcAlpha = targetArc;
      this.curWaitAlpha = targetWait;
      this.curVoiceLevel = clampedVoice;
      if (this.animPhase === 0.0) {
        this.animPhase = this.phaseOffsetSec() * 3.14;
      }
      return;
    }

    const smooth = 1.0 - Math.exp(-dt * 9.5);
    const fastSmooth = 1.0 - Math.exp(-dt * 15.0);
    const voiceSmooth = clampedVoice > this.curVoiceLevel
      ? (1.0 - Math.exp(-dt * 22.0))
      : (1.0 - Math.exp(-dt * 9.0));

    this.curVoiceLevel += (clampedVoice - this.curVoiceLevel) * voiceSmooth;
    this.curFreq += (targetFreq - this.curFreq) * smooth;
    this.animPhase = (this.animPhase + dt * this.curFreq) % (Math.PI * 200.0);

    this.curBobNorm += (targetBob - this.curBobNorm) * smooth;
    this.curTiltAmp += (targetTilt - this.curTiltAmp) * smooth;
    this.curBreathAmp += (targetBreath - this.curBreathAmp) * smooth;
    this.curLeftDeg += (targetLeftDeg - this.curLeftDeg) * smooth;
    this.curRightDeg += (targetRightDeg - this.curRightDeg) * smooth;
    this.curEyeSy += (targetEyeSy - this.curEyeSy) * fastSmooth;
    this.curThoughtAlpha += (targetThought - this.curThoughtAlpha) * smooth;
    this.curArcAlpha += (targetArc - this.curArcAlpha) * smooth;
    this.curWaitAlpha += (targetWait - this.curWaitAlpha) * smooth;
  }

  private drawBotCanvas(rawTimeSec: number): void {
    if (!this.canvasReady) {
      return;
    }
    const totalSize = this.avatarSize;
    if (totalSize <= 0) {
      return;
    }
    const c = this.ctx;
    c.clearRect(0, 0, totalSize, totalSize);

    const shape = this.avatarShape;
    const baseHex = resolveBotColorHex(this.avatarColor);
    const isDark = this.effectiveDark();
    const pal = buildBotPalette(baseHex, isDark);

    let drawSize = totalSize;
    if (this.selectedRing) {
      this.drawSelectionOutline(c, shape, totalSize);
      drawSize = totalSize * 0.68;
    }

    c.save();
    if (this.selectedRing) {
      const inset = (totalSize - drawSize) / 2.0;
      c.translate(inset, inset);
    }

    if (this.shapeOnly) {
      c.scale(drawSize / 100.0, drawSize / 100.0);
      drawShapeBody(c, shape, pal, isDark);
      c.restore();
      return;
    }

    const state = this.resolveEffectiveState(rawTimeSec);
    const blink = this.computeBlink(rawTimeSec, state);
    this.stepSmoothAvatarPose(rawTimeSec, state, blink);
    const t = this.animate ? this.animPhase : 0.0;
    this.stepAutonomousGaze(rawTimeSec, t, state);
    const poke = this.computePokeFrame(rawTimeSec);
    const style = this.effectiveStyle();

    if (style === 'official') {
      this.drawOfficial(c, shape, drawSize, baseHex, state, t, blink, poke);
    } else if (style === 'antenna') {
      this.drawAntenna(c, shape, drawSize, state, pal, isDark, t, blink, poke);
    } else if (style === 'visor') {
      this.drawVisor(c, shape, drawSize, state, pal, isDark, t, blink, poke);
    } else if (style === 'pixel') {
      this.drawPixel(c, shape, drawSize, state, pal, isDark, t, blink, poke);
    } else if (style === 'orb') {
      this.drawOrb(c, shape, drawSize, state, pal, isDark, t, blink, poke);
    } else {
      this.drawChassis(c, shape, drawSize, state, pal, isDark, t, blink, poke);
    }

    c.restore();
  }

  private drawChassis(
    c: CanvasRenderingContext2D,
    shape: string,
    s: number,
    state: string,
    pal: RokBotPalette,
    isDark: boolean,
    t: number,
    _blink: number,
    poke: RokAvatarPokeFrame
  ): void {
    c.save();
    const voiceScale = 1.0 + this.curVoiceLevel * 0.055;
    const breath = (!this.animate ? 1.0 : (1.0 + Math.sin(t) * this.curBreathAmp)) * voiceScale;
    const bob = !this.animate
      ? 0.0
      : (state === 'happy' ? (-Math.abs(Math.sin(t)) * s * this.curBobNorm) : (Math.sin(t) * s * this.curBobNorm));
    const tilt = this.animate ? (Math.sin(t * 0.82) * this.curTiltAmp) : 0.0;

    c.translate(s * 0.5 + this.gazeX * s * 0.022, s * 0.5 + bob + this.gazeY * s * 0.022);
    c.rotate(poke.angle + tilt);
    c.scale(breath * (1.0 + poke.bounce * 0.14), breath * (1.0 - poke.bounce * 0.10));
    c.translate(-s * 0.5, -s * 0.5);
    c.scale(s / 100.0, s / 100.0);
    drawShapeBody(c, shape, pal, isDark, 2.4);

    // Upper-right status signal beacon
    const bx = 74.0;
    const by = 22.0;
    const beaconColor = avatarSignalColor(state, pal);
    const activePulse = Math.max(this.curThoughtAlpha, this.curArcAlpha, this.curWaitAlpha, this.curVoiceLevel);
    const beaconScale = this.animate
      ? (0.94 + Math.abs(Math.sin(t * 1.35)) * (0.14 + activePulse * 0.28))
      : 1.0;
    const halo = (this.animate && activePulse > 0.05) ? ((t * 0.36) % 1.0) : 0.0;

    if (halo > 0.0) {
      const hr = 4.2 + halo * 7.2;
      c.strokeStyle = colorWithAlpha(beaconColor, (1.0 - halo) * 0.62 * activePulse);
      c.lineWidth = 1.8;
      c.beginPath();
      c.arc(bx, by, hr, 0, Math.PI * 2.0);
      c.stroke();
    }
    c.fillStyle = beaconColor;
    c.beginPath();
    c.arc(bx, by, 4.2 * beaconScale, 0, Math.PI * 2.0);
    c.fill();

    // Expressive eyes (continuous pose interpolation across mood changes)
    const gx = this.gazeX * 4.2 + (this.animate ? (Math.sin(t * 1.15) * 2.4 * this.curThoughtAlpha) : 0.0);
    const gy = this.gazeY * 3.8 - 1.8 * this.curThoughtAlpha;
    c.strokeStyle = '#FFFFFF';
    c.lineCap = 'round';

    if (state === 'sleeping') {
      c.lineWidth = 3.8;
      c.beginPath();
      c.arc(40.0, 54.0, 6.2, 0.2, Math.PI - 0.2, false);
      c.stroke();
      c.beginPath();
      c.arc(60.0, 50.0, 5.4, 0.2, Math.PI - 0.2, false);
      c.stroke();
    } else if (state === 'happy') {
      c.lineWidth = 4.2;
      c.beginPath();
      c.arc(40.0 + gx * 0.4, 56.0 + gy * 0.4, 6.2, Math.PI + 0.35, Math.PI * 2.0 - 0.35, false);
      c.stroke();
      c.beginPath();
      c.arc(60.0 + gx * 0.4, 52.0 + gy * 0.4, 5.4, Math.PI + 0.35, Math.PI * 2.0 - 0.35, false);
      c.stroke();
    } else {
      drawTiltedCapsule(c, 40.0 + gx, 54.0 + gy, 10.2, 23.5, this.curLeftDeg, this.curEyeSy, '#FFFFFF');
      drawTiltedCapsule(c, 60.0 + gx, 49.0 + gy, 10.2, 19.0, this.curRightDeg, this.curEyeSy, '#FFFFFF');
    }
    c.restore();
  }

  private drawAntenna(
    c: CanvasRenderingContext2D,
    shape: string,
    s: number,
    state: string,
    pal: RokBotPalette,
    isDark: boolean,
    t: number,
    blink: number,
    poke: RokAvatarPokeFrame
  ): void {
    c.save();
    let bob = 0.0;
    if (this.animate) {
      if (state === 'working') {
        bob = Math.sin(t * 8.0) * s * 0.022;
      } else if (state === 'happy') {
        bob = -Math.abs(Math.sin(t * 5.2)) * s * 0.036;
      } else if (state === 'sleeping') {
        bob = Math.sin(t * 1.3) * s * 0.006;
      } else {
        bob = Math.sin(t * 2.4) * s * 0.01;
      }
    }
    const swaySpeed = state === 'working' ? 8.0 : (state === 'thinking' ? 4.4 : 2.6);
    const sway = (this.animate ? (Math.sin(t * swaySpeed) * 0.14) : 0.0) + poke.bounce * 0.4;

    c.translate(s * 0.5 + this.gazeX * s * 0.02, s * 0.5 + bob + this.gazeY * s * 0.02);
    c.rotate(poke.angle);
    c.scale(1.0 + poke.bounce * 0.12, 1.0 - poke.bounce * 0.09);
    c.translate(-s * 0.5, -s * 0.5);
    c.scale(s / 100.0, s / 100.0);

    const activeTip = state === 'sleeping' ? pal.rim : avatarSignalColor(state, pal);
    const emitPulse = state === 'thinking' || state === 'working' || state === 'waiting' || state === 'error' || state === 'happy';
    for (let side = -1; side <= 1; side += 2) {
      const rootX = 50.0 + side * 14.0;
      const rootY = 27.0;
      const tipX = rootX + side * 6.0 + (this.animate ? Math.sin(t * 3.0 + side) * 2.2 : 0.0) + sway * 7.0;
      const tipY = 8.0 + Math.abs(sway) * 2.0;

      c.strokeStyle = pal.mid;
      c.lineWidth = 4.2;
      c.lineCap = 'round';
      c.beginPath();
      c.moveTo(rootX, rootY);
      c.quadraticCurveTo(rootX + side * 2.0, (rootY + tipY) / 2.0, tipX, tipY);
      c.stroke();

      if (emitPulse) {
        const pulse = this.animate ? ((t * 1.8 + (side > 0 ? 0.5 : 0.0)) % 1.0) : 0.4;
        const pr = 3.8 + pulse * 6.5;
        c.strokeStyle = colorWithAlpha(activeTip, (1.0 - pulse) * 0.6);
        c.lineWidth = 1.8;
        c.beginPath();
        c.arc(tipX, tipY, pr, 0, Math.PI * 2.0);
        c.stroke();
      }
      c.fillStyle = activeTip;
      c.beginPath();
      c.arc(tipX, tipY, 4.4, 0, Math.PI * 2.0);
      c.fill();
    }

    c.save();
    c.translate(50.0, 57.0);
    c.scale(0.84, 0.84);
    c.translate(-50.0, -50.0);
    drawShapeBody(c, shape, pal, isDark, 2.8);
    c.restore();

    const vw = 44.0;
    const vh = 24.0;
    const vx = 50.0 - vw / 2.0;
    const vy = 56.0 - vh / 2.0;
    c.fillStyle = '#0F172A';
    drawRoundedRectPath(c, vx, vy, vw, vh, vh * 0.45);
    c.fill();

    const gx = this.gazeX * vw * 0.10 + ((this.animate && state === 'thinking') ? (Math.sin(t * 4.5) * vw * 0.07) : 0.0);
    const gy = this.gazeY * vh * 0.12 + (state === 'thinking' ? (-vh * 0.06) : 0.0);
    const glintColor = (state === 'error' || state === 'waiting' || state === 'happy' || state === 'working')
      ? activeTip
      : pal.accent;

    for (let side = -1; side <= 1; side += 2) {
      const ex = vx + vw / 2.0 + side * vw * 0.21 + gx;
      const ey = vy + vh / 2.0 + gy;
      if (state === 'sleeping') {
        c.strokeStyle = '#FFFFFF';
        c.lineWidth = 2.8;
        c.lineCap = 'round';
        c.beginPath();
        c.arc(ex, ey, vw * 0.09, 0.2, Math.PI - 0.2, false);
        c.stroke();
      } else if (state === 'happy') {
        c.strokeStyle = '#FFFFFF';
        c.lineWidth = 3.0;
        c.lineCap = 'round';
        c.beginPath();
        c.arc(ex, ey + vh * 0.06, vw * 0.095, Math.PI + 0.35, Math.PI * 2.0 - 0.35, false);
        c.stroke();
      } else {
        const alertWide = (state === 'waiting' || state === 'error') ? 1.15 : 1.0;
        const eh = vh * 0.48 * Math.max(0.1, 1.0 - blink) * alertWide;
        const ew = vw * 0.18;
        c.fillStyle = '#FFFFFF';
        c.beginPath();
        c.ellipse(ex, ey, ew / 2.0, eh / 2.0, 0, 0, Math.PI * 2.0);
        c.fill();
        if (eh > 5.0) {
          c.fillStyle = glintColor;
          c.beginPath();
          c.arc(ex + this.gazeX * ew * 0.18 - ew * 0.12, ey - eh * 0.16, ew * 0.16, 0, Math.PI * 2.0);
          c.fill();
        }
      }
    }
    c.restore();
  }

  private drawVisor(
    c: CanvasRenderingContext2D,
    shape: string,
    s: number,
    state: string,
    pal: RokBotPalette,
    isDark: boolean,
    t: number,
    blink: number,
    poke: RokAvatarPokeFrame
  ): void {
    c.save();
    let bob = 0.0;
    if (this.animate) {
      if (state === 'working') {
        bob = Math.sin(t * 7.5) * s * 0.022;
      } else if (state === 'happy') {
        bob = -Math.abs(Math.sin(t * 5.0)) * s * 0.036;
      } else if (state === 'sleeping') {
        bob = Math.sin(t * 1.2) * s * 0.006;
      } else {
        bob = Math.sin(t * 2.0) * s * 0.01;
      }
    }

    c.translate(s * 0.5 + this.gazeX * s * 0.02, s * 0.5 + bob + this.gazeY * s * 0.02);
    c.rotate(poke.angle);
    c.scale(1.0 + poke.bounce * 0.10, 1.0 - poke.bounce * 0.08);
    c.translate(-s * 0.5, -s * 0.5);
    c.scale(s / 100.0, s / 100.0);
    drawShapeBody(c, shape, pal, isDark, 2.4);

    const vw = 50.0;
    const vh = 22.0;
    const vx = 50.0 - vw / 2.0;
    const vy = 52.0 - vh / 2.0;
    c.fillStyle = '#090D16';
    drawRoundedRectPath(c, vx, vy, vw, vh, 6.5);
    c.fill();

    c.strokeStyle = 'rgba(255,255,255,0.18)';
    c.lineWidth = 1.6;
    drawRoundedRectPath(c, vx, vy, vw, vh, 6.5);
    c.stroke();

    const led = state === 'thinking' ? pal.accent : avatarSignalColor(state, pal);
    c.strokeStyle = led;
    c.fillStyle = led;
    c.lineCap = 'round';
    c.lineJoin = 'round';

    if (state === 'thinking' || state === 'working') {
      const speed = state === 'working' ? 3.2 : 1.7;
      const pos = this.animate ? ((Math.sin(t * speed) + 1.0) * 0.5) : 0.5;
      const beamX = vx + vw * 0.18 + pos * vw * 0.64;
      const beamW = vw * 0.24;
      const beamGrad = c.createLinearGradient(beamX - beamW, 0, beamX + beamW, 0);
      beamGrad.addColorStop(0.0, colorWithAlpha(led, 0.0));
      beamGrad.addColorStop(0.5, led);
      beamGrad.addColorStop(1.0, colorWithAlpha(led, 0.0));
      c.save();
      drawRoundedRectPath(c, vx + vw * 0.08, vy + vh * 0.32, vw * 0.84, vh * 0.36, vh * 0.18);
      c.clip();
      c.fillStyle = beamGrad;
      c.fillRect(vx, vy, vw, vh);
      c.restore();
    } else {
      const gx = this.gazeX * vw * 0.08;
      const gy = this.gazeY * vh * 0.10;
      for (let side = -1; side <= 1; side += 2) {
        const cx = vx + vw / 2.0 + side * vw * 0.21 + gx;
        const cy = vy + vh / 2.0 + gy;
        if (state === 'happy') {
          c.lineWidth = 3.2;
          c.beginPath();
          c.moveTo(cx - vw * 0.08, cy + vh * 0.12);
          c.lineTo(cx, cy - vh * 0.12);
          c.lineTo(cx + vw * 0.08, cy + vh * 0.12);
          c.stroke();
        } else if (state === 'sleeping') {
          c.fillRect(cx - vw * 0.08, cy - 1.2, vw * 0.16, 2.4);
        } else {
          const alertWide = (state === 'waiting' || state === 'error') ? 1.20 : 1.0;
          const barH = vh * 0.46 * Math.max(0.12, 1.0 - blink) * alertWide;
          drawRoundedRectPath(c, cx - vw * 0.07, cy - barH / 2.0, vw * 0.14, barH, 2.6);
          c.fill();
        }
      }
    }
    c.restore();
  }

  private drawPixelDot(
    c: CanvasRenderingContext2D,
    mx: number,
    my: number,
    cellW: number,
    cellH: number,
    px: number,
    py: number,
    col: number,
    row: number,
    color: string
  ): void {
    c.fillStyle = color;
    c.fillRect(mx + (col + 0.65) * cellW, my + (row + 0.65) * cellH, px, py);
  }

  private drawPixel(
    c: CanvasRenderingContext2D,
    shape: string,
    s: number,
    state: string,
    pal: RokBotPalette,
    isDark: boolean,
    t: number,
    blink: number,
    poke: RokAvatarPokeFrame
  ): void {
    c.save();
    let bob = 0.0;
    if (this.animate) {
      if (state === 'happy') {
        bob = -Math.abs(Math.sin(t * 5.2)) * s * 0.036;
      } else if (state === 'working') {
        bob = Math.sin(t * 8.0) * s * 0.018;
      } else if (state === 'thinking') {
        bob = Math.sin(t * 3.2) * s * 0.012;
      } else if (state !== 'sleeping') {
        bob = Math.sin(t * 2.1) * s * 0.008;
      }
    }

    c.translate(s * 0.5, s * 0.5 + bob);
    c.rotate(poke.angle);
    c.scale(1.0 + poke.bounce * 0.10, 1.0 - poke.bounce * 0.08);
    c.translate(-s * 0.5, -s * 0.5);
    c.scale(s / 100.0, s / 100.0);
    drawShapeBody(c, shape, pal, isDark, 2.4);

    const mw = 42.0;
    const mh = 31.0;
    const mx = 50.0 - mw / 2.0;
    const my = 55.0 - mh / 2.0;
    const cellW = mw / 9.0;
    const cellH = mh / 7.0;
    const px = Math.max(1.2, cellW * 0.72);
    const py = Math.max(1.2, cellH * 0.72);

    c.fillStyle = '#0B101B';
    drawRoundedRectPath(c, mx, my, mw, mh, 6.0);
    c.fill();

    const eyeCol = state === 'error'
      ? '#F87171'
      : (state === 'waiting' ? '#FBBF24' : (state === 'happy' ? '#4ADE80' : '#F8FAFC'));
    const stepX = Math.round(this.gazeX * 0.8);
    const stepY = Math.round(this.gazeY * 0.7);

    if (state === 'sleeping') {
      const sleepCols: Array<number> = [1, 2, 5, 6];
      for (let i = 0; i < sleepCols.length; i++) {
        this.drawPixelDot(c, mx, my, cellW, cellH, px, py, sleepCols[i], 3, 'rgba(255,255,255,0.40)');
      }
    } else if (state === 'happy') {
      const smileCols: Array<number> = [1, 2, 3, 4, 5, 6];
      const smileRows: Array<number> = [3, 2, 3, 3, 2, 3];
      for (let i = 0; i < smileCols.length; i++) {
        this.drawPixelDot(c, mx, my, cellW, cellH, px, py, smileCols[i], smileRows[i], eyeCol);
      }
    } else if (state === 'thinking') {
      const activeIdx = this.animate ? (Math.floor(t * 4.0) % 3) : 1;
      for (let i = 0; i < 3; i++) {
        this.drawPixelDot(
          c,
          mx,
          my,
          cellW,
          cellH,
          px,
          py,
          2 + i * 2,
          3,
          i === activeIdx ? pal.accent : 'rgba(255,255,255,0.28)'
        );
      }
    } else if (state === 'working') {
      const phase = this.animate ? (Math.floor(t * 8.0) % 4) : 0;
      const spinCols: Array<number> = [2, 5, 5, 2];
      const spinRows: Array<number> = [2, 2, 4, 4];
      for (let idx = 0; idx < 4; idx++) {
        this.drawPixelDot(
          c,
          mx,
          my,
          cellW,
          cellH,
          px,
          py,
          spinCols[idx],
          spinRows[idx],
          idx === phase ? '#38BDF8' : 'rgba(255,255,255,0.45)'
        );
      }
      this.drawPixelDot(c, mx, my, cellW, cellH, px, py, 3, 3, '#FFFFFF');
      this.drawPixelDot(c, mx, my, cellW, cellH, px, py, 4, 3, '#FFFFFF');
    } else {
      const closed = blink > 0.55;
      const baseCols: Array<number> = [2, 5];
      for (let idx = 0; idx < baseCols.length; idx++) {
        const cc = Math.max(1, Math.min(6, baseCols[idx] + stepX));
        if (closed) {
          this.drawPixelDot(c, mx, my, cellW, cellH, px, py, cc, 3, eyeCol);
        } else {
          const topR = Math.max(1, Math.min(3, 2 + stepY));
          this.drawPixelDot(c, mx, my, cellW, cellH, px, py, cc, topR, eyeCol);
          this.drawPixelDot(c, mx, my, cellW, cellH, px, py, cc, topR + 1, eyeCol);
        }
      }
    }

    const barPhase = this.animate ? (Math.floor(t * 3.0) % 3) : 1;
    const topLedBase = state === 'sleeping'
      ? 'rgba(255,255,255,0.25)'
      : (state === 'error' || state === 'waiting' || state === 'happy' ? avatarSignalColor(state, pal) : pal.accent);
    for (let i = 0; i < 3; i++) {
      const chaseHighlight = (state === 'working' || state === 'thinking' || state === 'waiting') && i === barPhase;
      c.fillStyle = chaseHighlight ? '#FFFFFF' : topLedBase;
      c.fillRect(50.0 - 11.0 + i * 8.2, my - 6.2, 5.6, 2.8);
    }
    c.restore();
  }

  private drawOrb(
    c: CanvasRenderingContext2D,
    shape: string,
    s: number,
    state: string,
    pal: RokBotPalette,
    isDark: boolean,
    t: number,
    blink: number,
    poke: RokAvatarPokeFrame
  ): void {
    c.save();
    const speed = state === 'working' ? 4.2 : (state === 'thinking' ? 2.8 : (state === 'sleeping' ? 0.9 : 1.9));
    const wave = state === 'sleeping' ? 0.02 : (state === 'working' ? 0.065 : 0.04);
    const sx = this.animate ? (1.0 + wave * Math.sin(t * speed)) : 1.0;
    const sy = this.animate ? (1.0 + wave * Math.cos(t * speed * 1.15)) : 1.0;
    const cy = (this.animate && state === 'happy') ? (-Math.abs(Math.sin(t * 5.0)) * s * 0.036) : 0.0;
    const rot = (this.animate ? (Math.sin(t * speed * 0.7) * 0.035) : 0.0) + poke.angle;

    c.translate(s * 0.5 + this.gazeX * s * 0.028, s * 0.5 + cy + this.gazeY * s * 0.028);
    c.rotate(rot);
    c.scale(sx * (1.0 + poke.bounce * 0.14), sy * (1.0 - poke.bounce * 0.11));
    c.translate(-s * 0.5, -s * 0.5);
    c.scale(s / 100.0, s / 100.0);
    drawShapeBody(c, shape, pal, isDark, 2.4);

    const gx = this.gazeX * 4.5 + ((this.animate && state === 'thinking') ? (Math.sin(t * 4.0) * 3.0) : 0.0);
    const gy = this.gazeY * 4.0 + (state === 'thinking' ? -2.2 : 0.0);
    c.strokeStyle = '#FFFFFF';
    c.lineCap = 'round';

    if (state === 'sleeping') {
      c.lineWidth = 3.6;
      c.beginPath();
      c.arc(40.5, 52.0, 5.8, 0.2, Math.PI - 0.2, false);
      c.stroke();
      c.beginPath();
      c.arc(59.5, 49.0, 5.0, 0.2, Math.PI - 0.2, false);
      c.stroke();
    } else if (state === 'happy') {
      c.lineWidth = 4.0;
      c.beginPath();
      c.arc(40.5 + gx * 0.4, 54.0 + gy * 0.4, 5.8, Math.PI + 0.35, Math.PI * 2.0 - 0.35, false);
      c.stroke();
      c.beginPath();
      c.arc(59.5 + gx * 0.4, 50.0 + gy * 0.4, 5.2, Math.PI + 0.35, Math.PI * 2.0 - 0.35, false);
      c.stroke();
    } else {
      const alertWide = (state === 'waiting' || state === 'error') ? 1.14 : 1.0;
      const eyeSy = Math.max(0.1, 1.0 - blink) * alertWide;
      drawTiltedCapsule(c, 40.5 + gx, 52.0 + gy, 9.2, 22.0, -24.0, eyeSy, '#FFFFFF');
      drawTiltedCapsule(c, 59.5 + gx, 48.0 + gy, 9.2, 18.0, -24.0, eyeSy, '#FFFFFF');
    }

    const satSpeed = state === 'working'
      ? 3.4
      : (state === 'thinking' ? 2.2 : (state === 'sleeping' ? 0.4 : (state === 'idle' ? 1.1 : 2.0)));
    const satA = this.animate ? (t * satSpeed - 0.8) : -0.8;
    const satDist = 44.0;
    c.fillStyle = state === 'thinking' ? pal.accent : avatarSignalColor(state, pal);
    c.beginPath();
    c.arc(50.0 + Math.cos(satA) * satDist, 50.0 + Math.sin(satA) * satDist * 0.88, 4.6, 0, Math.PI * 2.0);
    c.fill();
    c.restore();
  }

  private drawOfficial(
    c: CanvasRenderingContext2D,
    shape: string,
    s: number,
    baseHex: string,
    state: string,
    t: number,
    _blink: number,
    poke: RokAvatarPokeFrame
  ): void {
    c.save();
    const voiceScale = 1.0 + this.curVoiceLevel * 0.062;
    const breath = (!this.animate ? 1.0 : (1.0 + Math.sin(t) * this.curBreathAmp)) * voiceScale;
    const bob = !this.animate
      ? 0.0
      : (state === 'happy' ? (-Math.abs(Math.sin(t)) * s * this.curBobNorm) : (Math.sin(t) * s * this.curBobNorm));
    const tilt = this.animate ? (Math.sin(t * 0.82) * this.curTiltAmp) : 0.0;

    c.translate(s * 0.5 + this.gazeX * s * 0.02, s * 0.5 + bob + this.gazeY * s * 0.02);
    c.rotate(poke.angle + tilt);
    c.scale(breath * (1.0 + poke.bounce * 0.14), breath * (1.0 - poke.bounce * 0.10));
    c.translate(-s * 0.5, -s * 0.5);
    c.scale(s / 100.0, s / 100.0);
    c.fillStyle = baseHex;
    traceBotShape(c, shape);
    c.fill();

    const gx = this.gazeX * 3.6 + (this.animate ? (Math.sin(t * 1.15) * 2.2 * this.curThoughtAlpha) : 0.0);
    const gy = this.gazeY * 3.2 - 1.6 * this.curThoughtAlpha;
    c.strokeStyle = '#FFFFFF';
    c.lineCap = 'round';

    if (state === 'sleeping') {
      c.lineWidth = 3.6;
      c.beginPath();
      c.arc(54.5, 35.5, 5.6, 0.2, Math.PI - 0.2, false);
      c.stroke();
      c.beginPath();
      c.arc(75.5, 25.5, 5.2, 0.2, Math.PI - 0.2, false);
      c.stroke();
    } else if (state === 'happy') {
      c.lineWidth = 3.8;
      c.beginPath();
      c.arc(54.5 + gx * 0.4, 37.0 + gy * 0.4, 5.6, Math.PI + 0.35, Math.PI * 2.0 - 0.35, false);
      c.stroke();
      c.beginPath();
      c.arc(75.5 + gx * 0.4, 27.0 + gy * 0.4, 5.2, Math.PI + 0.35, Math.PI * 2.0 - 0.35, false);
      c.stroke();
    } else if (state === 'error') {
      c.lineWidth = 3.8;
      const drawXEye = (ex: number, ey: number, r: number): void => {
        c.beginPath();
        c.moveTo(ex - r, ey - r);
        c.lineTo(ex + r, ey + r);
        c.moveTo(ex + r, ey - r);
        c.lineTo(ex - r, ey + r);
        c.stroke();
      };
      drawXEye(54.5 + gx, 35.0 + gy, 5.4);
      drawXEye(75.5 + gx, 25.0 + gy, 5.0);
    } else {
      drawTiltedCapsule(c, 54.5 + gx, 34.8 + gy, 8.6, 20.6, this.curLeftDeg, this.curEyeSy, '#FFFFFF');
      drawTiltedCapsule(c, 75.5 + gx, 24.8 + gy, 8.6, 19.6, this.curRightDeg, this.curEyeSy, '#FFFFFF');
    }

    // Smoothly faded orbital thought dots (never pop abruptly)
    if (this.curThoughtAlpha > 0.02) {
      for (let d = 0; d < 3; d++) {
        const pulse = (0.45 + 0.55 * Math.max(0.0, Math.sin(t * 1.6 - d * 1.1))) * this.curThoughtAlpha;
        c.fillStyle = 'rgba(255,255,255,' + pulse.toFixed(2) + ')';
        c.beginPath();
        c.arc(24.0 + d * 8.5, 22.0 - d * 4.0 + Math.sin(t * 1.2 + d) * 1.8, 2.2 + d * 0.6, 0, Math.PI * 2.0);
        c.fill();
      }
    }

    // Smoothly faded active speaking / working arc
    if (this.curArcAlpha > 0.02) {
      const arcStart = (t * 0.95) % (Math.PI * 2.0);
      c.strokeStyle = 'rgba(255,255,255,' + (0.72 * this.curArcAlpha).toFixed(2) + ')';
      c.lineWidth = 3.0;
      c.beginPath();
      c.arc(50.0, 50.0, 44.5, arcStart, arcStart + 1.30, false);
      c.stroke();
    }

    // Smoothly faded waiting / muted indicator ring
    if (this.curWaitAlpha > 0.02) {
      c.strokeStyle = 'rgba(255,255,255,' + (0.64 * this.curWaitAlpha).toFixed(2) + ')';
      c.lineWidth = 2.6;
      c.beginPath();
      c.arc(25.0, 25.0, 6.2 + Math.sin(t * 1.4) * 1.2, 0, Math.PI * 2.0);
      c.stroke();
    }
    c.restore();
  }

  @Builder
  private buildStatusDot(ratio: number) {
    if (this.statusBadgeColor().length > 0) {
      Row()
        .width(Math.max(10, Math.round(this.avatarSize * ratio)))
        .height(Math.max(10, Math.round(this.avatarSize * ratio)))
        .borderRadius(99)
        .backgroundColor(this.statusBadgeColor())
        .border({ width: 2, color: this.effectiveDark() ? '#141414' : '#FCFCFC' })
    }
  }

  private resolveGroupMemberIds(): Array<string> {
    if (this.memberIds.length > 0) {
      return this.memberIds;
    }
    if (this.agentId.length > 0) {
      const agents = this.rosterAgents.length > 0 ? this.rosterAgents : getRokAvatarHost().getAgents();
      for (let i = 0; i < agents.length; i++) {
        if (agents[i].id === this.agentId && agents[i].memberIds.length > 0) {
          return agents[i].memberIds;
        }
      }
    }
    return [];
  }

  private resolveGroupAvatarSlots(): Array<GroupAvatarSlot> {
    const _rev = this.ui.agentsRev;
    const effStyle = this.effectiveStyle();
    const _dark = this.ui.effectiveDark;
    if (_rev < 0 || effStyle.length < 0 || (_dark && false)) {
      return [];
    }
    const maxSlots = 4;
    const rawItems: Array<GroupAvatarSlot> = [];
    const profile = getRokAvatarHost().getProfile();
    const userLabel = (this.userDisplayName || profile.userName || profile.hostName || 'U').trim();
    const resolvedUserAvatar = this.userAvatarDataUrl.length > 0 ? this.userAvatarDataUrl : profile.avatarDataUrl;
    rawItems.push({
      key: 'u:' + userLabel + ':' + (resolvedUserAvatar.length > 0 ? 'img' : 'mono'),
      isUser: true,
      agentId: '',
      name: userLabel,
      avatarDataUrl: resolvedUserAvatar,
      avatarUrl: '',
      avatarColor: '',
      avatarShape: 'blob',
      x: 0,
      y: 0,
      size: this.avatarSize
    });

    const ids = this.resolveGroupMemberIds();
    const agents = this.rosterAgents.length > 0 ? this.rosterAgents : getRokAvatarHost().getAgents();
    const seenIds: Set<string> = new Set<string>();
    for (let i = 0; i < ids.length && rawItems.length < maxSlots; i++) {
      const mid = ids[i];
      if (mid.length === 0 || seenIds.has(mid)) {
        continue;
      }
      seenIds.add(mid);
      for (let j = 0; j < agents.length; j++) {
        const ag = agents[j];
        if (ag.id === mid && !ag.isGroup) {
          rawItems.push({
            key: 'b:' + ag.id + ':' + ag.avatarColor + ':' + ag.avatarShape + ':' + (ag.avatarDataUrl.length > 0 ? 'd' : ag.avatarUrl),
            isUser: false,
            agentId: ag.id,
            name: ag.name || 'Bot',
            avatarDataUrl: ag.avatarDataUrl,
            avatarUrl: ag.avatarUrl,
            avatarColor: ag.avatarColor,
            avatarShape: ag.avatarShape,
            x: 0,
            y: 0,
            size: this.avatarSize
          });
          break;
        }
      }
    }

    const layout = computeGroupClusterLayout(rawItems.length, this.avatarSize);
    const result: Array<GroupAvatarSlot> = [];
    for (let i = 0; i < rawItems.length && i < layout.length; i++) {
      const item = rawItems[i];
      const pos = layout[i];
      result.push({
        key: item.key + ':' + effStyle + ':' + String(i) + ':' + String(Math.round(pos.size)) + ':' + (_dark ? 'd' : 'l'),
        isUser: item.isUser,
        agentId: item.agentId,
        name: item.name,
        avatarDataUrl: item.avatarDataUrl,
        avatarUrl: item.avatarUrl,
        avatarColor: item.avatarColor,
        avatarShape: item.avatarShape,
        x: pos.x,
        y: pos.y,
        size: pos.size
      });
    }
    return result;
  }

  private groupRingWidth(): number {
    return Math.max(1.0, Math.min(2.4, this.avatarSize * (1.6 / 36.0)));
  }

  private groupRingColor(): string {
    return this.effectiveDark() ? '#141414' : '#FCFCFC';
  }

  private groupSlotBackdrop(slot: GroupAvatarSlot): string {
    if (slot.isUser || slot.avatarDataUrl.length > 0 || slot.avatarUrl.length > 0) {
      return this.groupRingColor();
    }
    return this.effectiveDark() ? '#26262B' : '#F2F3F5';
  }

  private groupSlotInnerSize(slot: GroupAvatarSlot): number {
    const inner = slot.size - this.groupRingWidth() * 2.0;
    return Math.max(10, Math.round(inner * 10) / 10);
  }

  @Builder
  private buildGroupAvatarCluster() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      if (this.resolveGroupAvatarSlots().length >= 2) {
        Stack({ alignContent: Alignment.TopStart }) {
          Repeat<GroupAvatarSlot>(this.resolveGroupAvatarSlots())
            .each((ri: RepeatItem<GroupAvatarSlot>) => {
              Stack({ alignContent: Alignment.Center }) {
                RokAvatar({
                  agentId: ri.item.isUser ? '' : ri.item.agentId,
                  moodState: 'idle',
                  name: ri.item.name,
                  avatarDataUrl: ri.item.avatarDataUrl,
                  avatarUrl: ri.item.avatarUrl,
                  avatarColor: ri.item.avatarColor,
                  avatarShape: ri.item.avatarShape,
                  styleOverride: this.styleOverride,
                  isGroup: false,
                  isUser: ri.item.isUser,
                  running: false,
                  animate: false,
                  hideStatusBadge: true,
                  interactivePoke: false,
                  avatarSize: this.groupSlotInnerSize(ri.item)
                })
              }
              .width(ri.item.size)
              .height(ri.item.size)
              .position({ x: ri.item.x, y: ri.item.y })
              .zIndex(ri.index + 1)
              .backgroundColor(this.groupSlotBackdrop(ri.item))
              .borderRadius(ri.item.size / 2)
              .border({ width: this.groupRingWidth(), color: this.groupRingColor() })
              .clip(true)
            })
            .key((slot: GroupAvatarSlot) => slot.key)
        }
        .width(this.avatarSize)
        .height(this.avatarSize)
      } else {
        Stack({ alignContent: Alignment.Center }) {
          RokIcon({
            name: 'users',
            iconSize: Math.round(this.avatarSize * 0.48),
            color: this.effectiveDark() ? '#E5E7EB' : '#374151',
            weight: FontWeight.Medium
          })
        }
        .width(this.avatarSize)
        .height(this.avatarSize)
        .backgroundColor(this.effectiveDark() ? '#26262B' : '#EFEFF4')
        .borderRadius(this.avatarSize / 2)
      }

      this.buildStatusDot(0.26)
    }
    .width(this.avatarSize)
    .height(this.avatarSize)
  }

  @Builder
  private buildProceduralBotBody() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      Canvas(this.ctx)
        .width(this.avatarSize)
        .height(this.avatarSize)
        .onReady(() => {
          this.canvasReady = true;
          this.syncTickerSubscription();
          this.drawBotCanvas(Date.now() / 1000.0);
        })

      this.buildStatusDot(0.24)
    }
    .width(this.avatarSize)
    .height(this.avatarSize)
    .onVisibleAreaChange([0.0, 0.05], (isExpanding: boolean, currentRatio: number) => {
      const vis = isExpanding || currentRatio > 0.01;
      if (this.isVisibleOnScreen !== vis) {
        this.isVisibleOnScreen = vis;
        this.syncTickerSubscription();
        if (vis && this.canvasReady && this.usesProceduralBotCanvas()) {
          this.drawBotCanvas(Date.now() / 1000.0);
        }
      }
    })
  }

  build() {
    if (this.hasCustomImage()) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Stack() {
          RokCachedImage({
            src: this.imageSource(),
            fit: ImageFit.Cover,
            syncImmediate: false
          })
        }
        .width(this.avatarSize)
        .height(this.avatarSize)
        .borderRadius(this.avatarSize / 2)
        .clip(true)

        this.buildStatusDot(0.26)
      }
      .width(this.avatarSize)
      .height(this.avatarSize)
    } else if (this.isGroup) {
      this.buildGroupAvatarCluster()
    } else if (this.isUser) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Stack({ alignContent: Alignment.Center }) {
          Text(this.initialText())
            .fontSize(Math.max(8, Math.round(this.avatarSize * (this.avatarSize <= 22 ? 0.48 : 0.42))))
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
        }
        .width(this.avatarSize)
        .height(this.avatarSize)
        .backgroundColor(this.userMonogramColor())
        .borderRadius(this.avatarSize / 2)

        this.buildStatusDot(0.26)
      }
      .width(this.avatarSize)
      .height(this.avatarSize)
    } else if (this.interactivePoke) {
      Column() {
        this.buildProceduralBotBody()
      }
      .clickEffect(RokHarmonyEffects.tactileLight())
      .onClick(() => {
        this.handleInteractivePoke();
      })
    } else {
      this.buildProceduralBotBody()
    }
  }
}
