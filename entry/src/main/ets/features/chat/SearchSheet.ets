import { LengthMetrics } from '@kit.ArkUI';
import { SearchMatchItem } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { formatActivityTime, RBL } from '../../theme/RokLocalize';
import { RokColor, RokTheme } from '../../theme/RokTheme';
import { RokIcon } from '../../components/common/RokIcon';
import { RokSegmentControl, RokSegmentItem } from '../../components/common/RokSegmentControl';

function buildHighlightedSnippet(snippet: string, keyword: string, normalHex: string, highlightHex: string): MutableStyledString {
  const safeText = snippet.length > 0 ? snippet : ' ';
  const styled = new MutableStyledString(safeText);
  styled.setStyle({
    start: 0,
    length: safeText.length,
    styledKey: StyledStringKey.FONT,
    styledValue: new TextStyle({
      fontColor: normalHex,
      fontSize: LengthMetrics.fp(14)
    })
  });
  const needle = keyword.trim().toLowerCase();
  if (needle.length > 0) {
    const hay = safeText.toLowerCase();
    let fromIdx = 0;
    while (fromIdx < hay.length) {
      const hit = hay.indexOf(needle, fromIdx);
      if (hit < 0) {
        break;
      }
      styled.setStyle({
        start: hit,
        length: needle.length,
        styledKey: StyledStringKey.FONT,
        styledValue: new TextStyle({
          fontColor: highlightHex,
          fontSize: LengthMetrics.fp(14),
          fontWeight: FontWeight.Bold
        })
      });
      fromIdx = hit + needle.length;
    }
  }
  return styled;
}

@ComponentV2({ freezeWhenInactive: true })
struct RokHighlightedSnippetText {
  @Param snippet: string = '';
  @Param keyword: string = '';
  @Param normalHex: string = '#6E6E73';
  @Param highlightHex: string = '#1677FF';

  private readonly ctrl: TextController = new TextController();
  private mounted: boolean = false;

  aboutToAppear(): void {
    this.mounted = true;
  }

  aboutToDisappear(): void {
    this.mounted = false;
  }

  @Monitor('snippet', 'keyword', 'normalHex', 'highlightHex')
  onSnippetChanged(): void {
    if (this.mounted) {
      this.applyHighlight();
    }
  }

  private applyHighlight(): void {
    try {
      this.ctrl.setStyledString(buildHighlightedSnippet(this.snippet, this.keyword, this.normalHex, this.highlightHex));
    } catch {}
  }

  build() {
    Text(undefined, { controller: this.ctrl })
      .fontSize(14)
      .fontColor(this.normalHex)
      .maxLines(2)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .onAppear(() => {
        this.applyHighlight();
      })
  }
}

@Builder
export function SearchRouteBuilder(): void {
  RokRouteDestination({ routeName: 'search' }) {
    SearchRouteView()
  }
}

@ComponentV2
struct SearchRouteView {
  @Local private store: RokAppStore = RokAppStore.getInstance();
  @Local private ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    SearchSheet({
      activeAgentId: this.store.activeAgentId,
      onSelectMatch: (aid: string, _entryId: string) => {
        this.ws.resetToChatRoute(aid);
      },
      onClose: () => this.ws.popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct SearchSheet {
  @Param activeAgentId: string = '';
  @Event onSelectMatch: (agentId: string, entryId: string) => void = () => {};
  @Event onClose: () => void = () => {};

  @Local ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local scope: string = 'global'; // 'global' | 'current' | 'media'
  @Local query: string = '';
  @Local loading: boolean = false;
  @Local results: Array<SearchMatchItem> = [];
  @Local searchedOnce: boolean = false;

  private debounceTimer: number = -1;
  private searchSeq: number = 0;
  private readonly store: RokAppStore = RokAppStore.getInstance();

  aboutToDisappear(): void {
    if (this.debounceTimer !== -1) {
      clearTimeout(this.debounceTimer);
      this.debounceTimer = -1;
    }
  }


  private scopeItems(): Array<RokSegmentItem> {
    void this.ui.appLanguage;
    const list: Array<RokSegmentItem> = [
      { id: 'global', label: RBL($r('app.string.all_chats')) },
      { id: 'media', label: RBL($r('app.string.media')) }
    ];
    if (this.activeAgentId.length > 0) {
      list.splice(1, 0, { id: 'current', label: RBL($r('app.string.current_chat')) });
    }
    return list;
  }

  private scheduleInstantSearch(): void {
    if (this.debounceTimer !== -1) {
      clearTimeout(this.debounceTimer);
      this.debounceTimer = -1;
    }
    if (this.query.trim().length === 0) {
      this.results = [];
      this.searchedOnce = false;
      this.loading = false;
      return;
    }
    this.debounceTimer = setTimeout(() => {
      this.debounceTimer = -1;
      void this.runSearch();
    }, 180);
  }

  private mergeUniqueMatches(primary: Array<SearchMatchItem>, extra: Array<SearchMatchItem>): Array<SearchMatchItem> {
    if (extra.length === 0) return primary;
    const seen = new Set<string>();
    const out: Array<SearchMatchItem> = [];
    for (let i = 0; i < primary.length; i++) {
      const key = primary[i].agentId + '::' + primary[i].entryId;
      seen.add(key);
      out.push(primary[i]);
    }
    for (let i = 0; i < extra.length; i++) {
      const key = extra[i].agentId + '::' + extra[i].entryId;
      if (!seen.has(key)) {
        seen.add(key);
        out.push(extra[i]);
      }
    }
    return out;
  }

  private async runSearch(): Promise<void> {
    const q = this.query.trim();
    const seq = ++this.searchSeq;
    if (q.length === 0) {
      this.results = [];
      this.searchedOnce = false;
      return;
    }
    this.loading = true;
    this.searchedOnce = true;
    try {
      const core = this.store.requireCore();
      if (this.scope === 'current' && this.activeAgentId.length > 0) {
        const bundle = await core.searchConversation(this.activeAgentId, q, 0);
        let merged = bundle.matches;
        try {
          const full = await core.searchTranscriptsFullHistory(q, this.activeAgentId, 0);
          merged = this.mergeUniqueMatches(merged, full.matches);
        } catch {}
        if (seq === this.searchSeq) {
          this.results = merged;
        }
      } else {
        const bundle = await core.searchGlobal(q, this.scope === 'media');
        let merged = bundle.matches;
        if (this.scope !== 'media') {
          try {
            const full = await core.searchTranscriptsFullHistory(q, '', 0);
            merged = this.mergeUniqueMatches(merged, full.matches);
          } catch {}
        }
        if (seq === this.searchSeq) {
          this.results = merged;
        }
      }
    } catch {
      if (seq === this.searchSeq) {
        this.results = [];
      }
    }
    if (seq === this.searchSeq) {
      this.loading = false;
    }
  }

  build() {
    Column({ space: 12 }) {
      // Official Full-Screen Search Top Row powered by native HarmonyOS Search component
      Row({ space: 8 }) {
        Row() {
          RokIcon({ name: 'chevronLeft', iconSize: 22, color: RokColor.textPrimary, weight: FontWeight.Medium })
        }
        .width(44)
        .height(44)
        .justifyContent(FlexAlign.Center)
        .backgroundColor(RokColor.glassBg)
        .borderRadius(22)
        .border({ width: 0.6, color: RokColor.glassBorder })
        .shadow({ radius: 16, color: RokColor.glassShadow, offsetX: 0, offsetY: 3 })
        .onClick(() => this.onClose())

        Search({
          value: this.query,
          placeholder: RBL($r('app.string.search_chats_bots_or_files'))
        })
          .layoutWeight(1)
          .height(44)
          .backgroundColor(RokColor.glassBg)
          .fontColor(RokColor.textPrimary)
          .placeholderColor(RokColor.textTertiary)
          .textFont({ size: 16 })
          .border({ width: 0.6, color: RokColor.glassBorder })
          .shadow({ radius: 16, color: RokColor.glassShadow, offsetX: 0, offsetY: 3 })
          .defaultFocus(true)
          .onChange((val: string) => {
            this.query = val;
            this.scheduleInstantSearch();
          })
          .onSubmit(() => {
            void this.runSearch();
          })
      }
      .width('100%')
      .padding({
        left: 12,
        right: 12,
        top: Math.max(8, this.ui.avoidTopVp + 6)
      })

      Row() {
        RokSegmentControl({
          items: this.scopeItems(),
          selectedId: this.scope,
          onChange: (nextScope: string) => {
            this.scope = nextScope;
            if (this.query.trim().length > 0) {
              void this.runSearch();
            }
          }
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      if (this.loading) {
        Column() {
          LoadingProgress()
            .width(32)
            .height(32)
            .color(RokColor.textSecondary)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.results.length === 0) {
        Column({ space: 8 }) {
          Text(
            this.searchedOnce
              ? RBL($r('app.string.no_matching_results'))
              : RBL($r('app.string.type_a_keyword_and_press_enter_to_search'))
          )
            .fontSize(15)
            .fontColor(RokColor.textSecondary)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 8 }) {
          Repeat<SearchMatchItem>(this.results)
            .each((ri: RepeatItem<SearchMatchItem>) => {
              ListItem() {
                Column({ space: 4 }) {
                  Row() {
                    Text(ri.item.agentName || ri.item.title || 'RokBot')
                      .fontSize(16)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(RokColor.textPrimary)
                      .layoutWeight(1)
                    Text(formatActivityTime(ri.item.timestampMs))
                      .fontSize(13)
                      .fontColor(RokColor.textTertiary)
                  }
                  .width('100%')

                  RokHighlightedSnippetText({
                    snippet: ri.item.snippet,
                    keyword: this.query,
                    normalHex: RokTheme.hex(RokColor.textSecondary, this.ui.effectiveDark),
                    highlightHex: RokTheme.hex(RokColor.blueAccent, this.ui.effectiveDark)
                  })
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')
                .padding(14)
                .backgroundColor(RokColor.cardBg)
                .borderRadius(16)
                .border({ width: 0.8, color: RokColor.cardBorder })
                .onClick(() => {
                  this.onSelectMatch(
                    ri.item.agentId.length > 0 ? ri.item.agentId : this.activeAgentId,
                    ri.item.entryId
                  );
                  this.onClose();
                })
              }
            })
            .key((item: SearchMatchItem, idx: number) => item.id + '_' + String(idx))
            .virtualScroll({
              totalCount: this.results.length,
              reusable: true,
              memoryOptimizationStrategy: RepeatMemOptStrategy.ENABLE_AUTO_CACHE_OPTIMIZATION
            })
        }
        .cachedCount(8)
        .width('100%')
        .layoutWeight(1)
        .padding({
          left: 16,
          right: 16,
          bottom: Math.max(20, this.ui.avoidBottomVp + 12)
        })
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
