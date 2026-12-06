import { CustomPhraseItem, SuggestionCandidate, SuggestionSettings } from '@rokbot/core';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';
import { RokUiStateV2 } from '../../state/RokUiStateV2';

// Pure local matcher aligned with iOS RBSuggestionsHabitMatch:
// Ranks prefix (3) > substring (2) > ordered character subsequence (1), zero network calls.
export function matchLocalHabitScore(draft: string, candidate: string): number {
  const needle = draft.trim().toLowerCase();
  const hay = candidate.trim().toLowerCase();
  if (needle.length === 0 || hay.length === 0 || hay === needle) {
    return 0;
  }
  if (hay.startsWith(needle)) {
    return 3;
  }
  if (hay.indexOf(needle) >= 0) {
    return 2;
  }
  let ni = 0;
  for (let hi = 0; hi < hay.length && ni < needle.length; hi++) {
    if (hay.charAt(hi) === needle.charAt(ni)) {
      ni++;
    }
  }
  return ni === needle.length ? 1 : 0;
}

interface ScoredCandidate {
  text: string;
  score: number;
}

@ComponentV2({ freezeWhenInactive: true })
export struct SuggestionBar {
  @Param visible: boolean = false;
  @Local ui: RokUiStateV2 = RokUiStateV2.connect();
  private get isDark(): boolean { return this.ui.effectiveDark; }
  @Param loading: boolean = false;
  @Param draftText: string = '';
  @Param aiCompletionSuffix: string = '';
  @Param settings: SuggestionSettings = {
    enabled: true,
    aiEnabled: true,
    completionEnabled: true,
    learningEnabled: true,
    localCompletionEnabled: true
  };
  @Param phrases: Array<CustomPhraseItem> = [];
  @Param remoteSuggestions: Array<SuggestionCandidate> = [];
  @Param completionPool: Array<string> = [];

  @Event onTapSendSuggestion: (item: SuggestionCandidate) => void = () => {};
  @Event onDismissSuggestion: (item: SuggestionCandidate) => void = () => {};
  @Event onDismissAllSuggestions: () => void = () => {};
  @Event onApplyLocalCompletion: (completedText: string) => void = () => {};
  @Event onAcceptAiCompletion: (suffix: string) => void = () => {};
  @Event onDismissAiCompletion: () => void = () => {};

  private readonly skeletonWidths: Array<number> = [88, 118, 74];


  private nonPhraseCount(pills: Array<SuggestionCandidate>): number {
    let count = 0;
    for (let i = 0; i < pills.length; i++) {
      if (pills[i].source !== 'phrase') {
        count++;
      }
    }
    return count;
  }

  private emptyFocusPills(): Array<SuggestionCandidate> {
    const out: Array<SuggestionCandidate> = [];
    const seen: Set<string> = new Set<string>();

    // 1. Custom phrases first
    for (let i = 0; i < this.phrases.length; i++) {
      const ph = this.phrases[i];
      const key = ph.text.trim();
      if (key.length > 0 && !seen.has(key)) {
        seen.add(key);
        out.push({
          id: 'phrase_' + ph.id,
          text: key,
          source: 'phrase',
          score: 100
        });
      }
    }

    // 2. Remote suggestions (phrases from Host + up to 3 AI/habit items; zero static presets)
    let nonPhraseCount = 0;
    for (let i = 0; i < this.remoteSuggestions.length; i++) {
      const cand = this.remoteSuggestions[i];
      const key = cand.text.trim();
      if (key.length === 0 || seen.has(key)) {
        continue;
      }
      if (cand.source === 'phrase') {
        seen.add(key);
        out.push(cand);
        continue;
      }
      if (nonPhraseCount >= 3) {
        continue;
      }
      if (cand.source === 'model' && !this.settings.aiEnabled) {
        continue;
      }
      if (cand.source === 'habit' && !this.settings.learningEnabled) {
        continue;
      }
      seen.add(key);
      out.push(cand);
      nonPhraseCount++;
    }
    return out;
  }

  private localDraftCompletions(): Array<string> {
    if (!this.settings.localCompletionEnabled || this.draftText.trim().length === 0) {
      return [];
    }
    const scored: Array<ScoredCandidate> = [];
    const seen: Set<string> = new Set<string>();

    for (let i = 0; i < this.phrases.length; i++) {
      const txt = this.phrases[i].text.trim();
      if (txt.length > 0 && !seen.has(txt)) {
        const sc = matchLocalHabitScore(this.draftText, txt);
        if (sc > 0) {
          seen.add(txt);
          scored.push({ text: txt, score: sc + 0.5 });
        }
      }
    }
    for (let i = 0; i < this.completionPool.length; i++) {
      const txt = this.completionPool[i].trim();
      if (txt.length > 0 && !seen.has(txt)) {
        const sc = matchLocalHabitScore(this.draftText, txt);
        if (sc > 0) {
          seen.add(txt);
          scored.push({ text: txt, score: sc });
        }
      }
    }
    scored.sort((a: ScoredCandidate, b: ScoredCandidate): number => b.score - a.score);
    const result: Array<string> = [];
    for (let i = 0; i < scored.length && i < 3; i++) {
      result.push(scored[i].text);
    }
    return result;
  }

  private hasAiCompletion(): boolean {
    return this.settings.completionEnabled && this.aiCompletionSuffix.length > 0 && this.draftText.trim().length >= 2;
  }

  build() {
    if (this.settings.enabled && this.visible) {
      if (this.draftText.trim().length === 0) {
        if (this.emptyFocusPills().length > 0 || (this.loading && this.settings.aiEnabled)) {
          Scroll() {
            Row({ space: 8 }) {
              Repeat<SuggestionCandidate>(this.emptyFocusPills())
                .each((ri: RepeatItem<SuggestionCandidate>) => {
                Row({ space: 6 }) {
                  if (ri.item.source === 'phrase') {
                    RokIcon({ name: 'bolt', iconSize: 13, color: RokColor.blueAccent })
                  } else if (ri.item.source === 'model') {
                    RokIcon({ name: 'sparkles', iconSize: 13, color: RokColor.textSecondary })
                  } else if (ri.item.source === 'habit') {
                    RokIcon({ name: 'bolt', iconSize: 13, color: RokColor.textSecondary })
                  }
                  Text(ri.item.text)
                    .fontSize(13.5)
                    .fontColor(ri.item.source === 'phrase' ? RokColor.blueAccent : RokColor.textPrimary)
                    .fontWeight(ri.item.source === 'phrase' ? FontWeight.Medium : FontWeight.Normal)
                    .maxLines(1)
                    .constraintSize({ maxWidth: 224 })
                    .textOverflow({ overflow: TextOverflow.Ellipsis })

                  if (ri.item.source !== 'phrase') {
                    Row() {
                      RokIcon({ name: 'close', iconSize: 12, color: RokColor.textTertiary })
                    }
                    .width(24)
                    .height(24)
                    .justifyContent(FlexAlign.Center)
                    .hitTestBehavior(HitTestMode.Block)
                    .onClick(() => {
                      this.onDismissSuggestion(ri.item);
                    })
                  }
                }
                .height(34)
                .padding({ left: 13, right: ri.item.source !== 'phrase' ? 6 : 13 })
                .alignItems(VerticalAlign.Center)
                .backgroundColor(Color.Transparent)
                .backgroundEffect(RokHarmonyEffects.suggestionGlassEffect(this.isDark, ri.item.source === 'phrase'))
                .systemMaterial(RokHarmonyEffects.suggestionGlassMaterial(this.isDark, ri.item.source === 'phrase'))
                .borderRadius(17)
                .border({
                  width: 0.8,
                  color: RokHarmonyEffects.suggestionGlassBorder(ri.item.source === 'phrase')
                })
                .shadow({ radius: 10, color: RokColor.chipShadow, offsetX: 0, offsetY: 2 })
                .focusable(false)
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => {
                  this.onTapSendSuggestion(ri.item);
                })
              })
                .key((item: SuggestionCandidate) => item.id + '_' + item.text)

              if (this.loading && this.settings.aiEnabled && this.nonPhraseCount(this.emptyFocusPills()) === 0) {
                Repeat<number>(this.skeletonWidths)
                  .each((sk: RepeatItem<number>) => {
                  Row({ space: 6 }) {
                    if (sk.index === 0) {
                      SymbolGlyph($r('sys.symbol.wand_and_stars'))
                        .fontSize(13)
                        .fontColor([RokColor.blueAccent])
                        .symbolEffect(new PulseSymbolEffect(), true)
                    }
                    Row()
                      .width(Math.max(32, sk.item - (sk.index === 0 ? 46 : 28)))
                      .height(10)
                      .borderRadius(5)
                      .linearGradient({
                        direction: GradientDirection.Right,
                        colors: this.isDark
                          ? [['#1FFFFFFF', 0.0], ['#3DFFFFFF', 0.5], ['#1FFFFFFF', 1.0]]
                          : [['#14141414', 0.0], ['#29141414', 0.5], ['#14141414', 1.0]]
                      })
                  }
                  .width(sk.item)
                  .height(34)
                  .padding({ left: 13, right: 13 })
                  .alignItems(VerticalAlign.Center)
                  .backgroundColor(Color.Transparent)
                  .backgroundEffect(RokHarmonyEffects.suggestionGlassEffect(this.isDark, false))
                  .systemMaterial(RokHarmonyEffects.suggestionGlassMaterial(this.isDark, false))
                  .borderRadius(17)
                  .border({ width: 0.8, color: RokHarmonyEffects.suggestionGlassBorder(false) })
                  .transition(RokHarmonyEffects.inlineCardTransition())
                })
                  .key((w: number, idx: number) => 'skel_' + String(idx) + '_' + String(w))
              }

              if (this.nonPhraseCount(this.emptyFocusPills()) >= 2) {
                Row() {
                  RokIcon({ name: 'close', iconSize: 13, color: RokColor.textSecondary })
                }
                .width(34)
                .height(34)
                .justifyContent(FlexAlign.Center)
                .backgroundColor(Color.Transparent)
                .backgroundEffect(RokHarmonyEffects.suggestionGlassEffect(this.isDark, false))
                .systemMaterial(RokHarmonyEffects.suggestionGlassMaterial(this.isDark, false))
                .borderRadius(17)
                .border({ width: 0.8, color: RokHarmonyEffects.suggestionGlassBorder(false) })
                .shadow({ radius: 10, color: RokColor.chipShadow, offsetX: 0, offsetY: 2 })
                .focusable(false)
                .clickEffect(RokHarmonyEffects.tactileLight())
                .onClick(() => {
                  this.onDismissAllSuggestions();
                })
              }
            }
            .padding({ left: 12, right: 12, top: 3, bottom: 3 })
          }
          .align(Alignment.Start)
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .backgroundColor(Color.Transparent)
          .hitTestBehavior(HitTestMode.Transparent)
          .width('100%')
          .transition(RokHarmonyEffects.suggestionStripTransition())
        }
      } else if (this.hasAiCompletion() || this.localDraftCompletions().length > 0) {
        Scroll() {
          Row({ space: 8 }) {
            if (this.hasAiCompletion()) {
              Row({ space: 6 }) {
                RokIcon({ name: 'tabArrow', iconSize: 13, color: RokColor.blueAccent })
                Text(RBL($r('app.string.complete')))
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(RokColor.blueAccent)
                Text(this.aiCompletionSuffix)
                  .fontSize(13.5)
                  .fontColor(RokColor.textPrimary)
                  .maxLines(1)
                  .constraintSize({ maxWidth: 210 })
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Row() {
                  RokIcon({ name: 'close', iconSize: 12, color: RokColor.textTertiary })
                }
                .width(22)
                .height(22)
                .justifyContent(FlexAlign.Center)
                .hitTestBehavior(HitTestMode.Block)
                .onClick(() => {
                  this.onDismissAiCompletion();
                })
              }
              .height(34)
              .padding({ left: 12, right: 6 })
              .alignItems(VerticalAlign.Center)
              .backgroundColor(Color.Transparent)
              .backgroundEffect(RokHarmonyEffects.suggestionGlassEffect(this.isDark, true))
              .systemMaterial(RokHarmonyEffects.suggestionGlassMaterial(this.isDark, true))
              .borderRadius(17)
              .border({ width: 0.8, color: RokHarmonyEffects.suggestionGlassBorder(true) })
              .shadow({ radius: 10, color: RokColor.chipShadow, offsetX: 0, offsetY: 2 })
              .focusable(false)
              .clickEffect(RokHarmonyEffects.tactileLight())
              .onClick(() => {
                this.onAcceptAiCompletion(this.aiCompletionSuffix);
              })
            }

            Repeat<string>(this.localDraftCompletions())
              .each((ri: RepeatItem<string>) => {
              Row({ space: 5 }) {
                Text(ri.item)
                  .fontSize(13.5)
                  .fontColor(RokColor.textPrimary)
                  .maxLines(1)
                  .constraintSize({ maxWidth: 240 })
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .height(34)
              .padding({ left: 13, right: 13 })
              .alignItems(VerticalAlign.Center)
              .backgroundColor(Color.Transparent)
              .backgroundEffect(RokHarmonyEffects.suggestionGlassEffect(this.isDark, false))
              .systemMaterial(RokHarmonyEffects.suggestionGlassMaterial(this.isDark, false))
              .borderRadius(17)
              .border({
                width: 0.9,
                color: RokHarmonyEffects.suggestionGlassBorder(false),
                style: BorderStyle.Dashed
              })
              .shadow({ radius: 10, color: RokColor.chipShadow, offsetX: 0, offsetY: 2 })
              .focusable(false)
              .clickEffect(RokHarmonyEffects.tactileLight())
              .onClick(() => {
                this.onApplyLocalCompletion(ri.item);
              })
            })
              .key((comp: string, idx: number) => 'comp_' + String(idx) + '_' + comp)
          }
          .padding({ left: 12, right: 12, top: 3, bottom: 3 })
        }
        .align(Alignment.Start)
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .backgroundColor(Color.Transparent)
        .hitTestBehavior(HitTestMode.Transparent)
        .width('100%')
        .transition(RokHarmonyEffects.suggestionStripTransition())
      }
    }
  }
}
