import { SubHeaderV2, SubHeaderV2Title } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { RokIcon } from '../../components/common/RokIcon';
import { RokLogoMark } from '../../components/common/RokLogoMark';
import { RokPageHeader } from '../../components/common/RokPageHeader';
import { RokStatusBadge } from '../../components/common/RokSurfaceKit';
import { RokAppStore } from '../../state/RokAppStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RokRouteDestination, RokWorkspaceController } from '../../state/RokWorkspaceController';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import { RokColor } from '../../theme/RokTheme';

const URL_MAIN_GITHUB: string = 'https://github.com/hongfaqiu/rokbot';
const URL_HARMONY_GITHUB: string = 'https://github.com/qq124414/RokBot-for-HarmonyOS-NEXT';
const URL_ISSUES: string = 'https://github.com/hongfaqiu/rokbot/issues';
const URL_WEBSITE: string = 'https://rokbot.cosfoc.com';
const URL_LICENSE: string = 'https://github.com/hongfaqiu/rokbot/blob/main/LICENSE';
const URL_SECURITY: string = 'https://github.com/hongfaqiu/rokbot/blob/main/SECURITY.md';

interface AboutLinkItem {
  id: string;
  title: string;
  desc: string;
  displayValue: string;
  url: string;
}

@Builder
export function AboutRokBotRouteBuilder(): void {
  RokRouteDestination({ routeName: 'about' }) {
    AboutRokBotRouteView()
  }
}

@ComponentV2
struct AboutRokBotRouteView {
  private readonly ws: RokWorkspaceController = RokWorkspaceController.connect();

  build() {
    AboutRokBotSheet({
      onClose: () => this.ws.popRoute()
    })
  }
}

@ComponentV2({ freezeWhenInactive: true })
export struct AboutRokBotSheet {
  @Param isModalSheet: boolean = false;
  @Event onClose: () => void = () => {};

  @Local private ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local private store: RokAppStore = RokAppStore.getInstance();

  private linkRows(): Array<AboutLinkItem> {
    return [
      {
        id: 'main_repo',
        title: RBL($r('app.string.b1_about_main_repo')),
        desc: RBL($r('app.string.b1_about_main_repo_desc')),
        displayValue: 'github.com/hongfaqiu/rokbot',
        url: URL_MAIN_GITHUB
      },
      {
        id: 'harmony_repo',
        title: RBL($r('app.string.b1_about_harmony_repo')),
        desc: RBL($r('app.string.b1_about_harmony_repo_desc')),
        displayValue: 'github.com/qq124414/RokBot-for-HarmonyOS-NEXT',
        url: URL_HARMONY_GITHUB
      },
      {
        id: 'issues',
        title: RBL($r('app.string.b1_about_issues')),
        desc: RBL($r('app.string.b1_about_issues_desc')),
        displayValue: 'github.com/hongfaqiu/rokbot/issues',
        url: URL_ISSUES
      },
      {
        id: 'website',
        title: RBL($r('app.string.b1_about_website')),
        desc: RBL($r('app.string.b1_about_website_desc')),
        displayValue: 'rokbot.cosfoc.com',
        url: URL_WEBSITE
      },
      {
        id: 'license',
        title: RBL($r('app.string.b1_about_license')),
        desc: RBL($r('app.string.b1_about_license_desc')),
        displayValue: 'RokBot Noncommercial License 1.0',
        url: URL_LICENSE
      },
      {
        id: 'security',
        title: RBL($r('app.string.b1_about_security')),
        desc: RBL($r('app.string.b1_about_security_desc')),
        displayValue: 'SECURITY.md',
        url: URL_SECURITY
      }
    ];
  }

  private openExternal(url: string): void {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      void ctx.openLink(url, { appLinkingOnly: false });
    } catch {
      // Ignore if system browser unavailable
    }
  }

  build() {
    Column() {
      // Modal presentation uses the native bindSheet title + close button instead.
      if (!this.isModalSheet) {
        RokPageHeader({
          title: RBL($r('app.string.b1_about_and_disclaimer')),
          bottomPadding: 10,
          onBack: () => this.onClose()
        })
      }

      Scroll() {
        Column({ space: 16 }) {
          // Hero Card
          Column({ space: 8 }) {
            RokLogoMark({ logoSize: 60 })

            Text('RokBot')
              .fontSize(21)
              .fontWeight(FontWeight.Bold)
              .fontColor(RokColor.textPrimary)

            Text(RBL($r('app.string.b1_about_client_version_fmt'), '1.31.0 (1310002)'))
              .fontSize(13)
              .fontColor(RokColor.textSecondary)

            if (this.store.hostStatus.version.trim().length > 0) {
              RokStatusBadge({
                text: RBL($r('app.string.b1_about_host_version_fmt'), this.store.hostStatus.version.trim()),
                iconName: 'checkCircle',
                tone: 'info'
              })
            }

            Text(RBL($r('app.string.b1_about_hero_summary')))
              .fontSize(13.5)
              .fontColor(RokColor.textSecondary)
              .textAlign(TextAlign.Center)
              .lineHeight(20)
              .padding({ top: 4 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .padding({ left: 18, right: 18, top: 20, bottom: 18 })
          .backgroundColor(RokColor.cardBg)
          .borderRadius(20)
          .border({ width: 0.8, color: RokColor.cardBorder })

          // Links Group
          Column({ space: 6 }) {
            SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.b1_about_rokbot_section')) }) })

            Column() {
              Repeat<AboutLinkItem>(this.linkRows())
                .each((ri: RepeatItem<AboutLinkItem>) => {
                  Column() {
                    Row({ space: 10 }) {
                      Column({ space: 3 }) {
                        Text(ri.item.title)
                          .fontSize(15.5)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(RokColor.textPrimary)
                        Text(ri.item.desc)
                          .fontSize(12.5)
                          .fontColor(RokColor.textSecondary)
                        Text(ri.item.displayValue)
                          .fontSize(12)
                          .fontColor(RokColor.blueAccent)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      RokIcon({ name: 'link', iconSize: 15, color: RokColor.blueAccent })
                    }
                    .width('100%')
                    .padding({ left: 16, right: 14, top: 12, bottom: 12 })
                    .clickEffect(RokHarmonyEffects.tactileLight())
                    .onClick(() => {
                      this.openExternal(ri.item.url);
                    })

                    if (ri.index < this.linkRows().length - 1) {
                      Divider().color(RokColor.divider).strokeWidth(0.6).margin({ left: 16 })
                    }
                  }
                  .width('100%')
                })
                .key((item: AboutLinkItem) => item.id + '_' + item.title)
            }
            .width('100%')
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.8, color: RokColor.cardBorder })
            .clip(true)
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')

          // Disclaimer Card
          Column({ space: 6 }) {
            SubHeaderV2({ title: new SubHeaderV2Title({ primaryTitle: RBL($r('app.string.b1_disclaimer_section')) }) })

            Column({ space: 10 }) {
              Text(RBL($r('app.string.b1_disclaimer_p1')))
                .fontSize(13)
                .fontColor(RokColor.textSecondary)
                .lineHeight(20)

              Text(RBL($r('app.string.b1_disclaimer_p2')))
                .fontSize(13)
                .fontColor(RokColor.textSecondary)
                .lineHeight(20)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(16)
            .backgroundColor(RokColor.cardBg)
            .borderRadius(18)
            .border({ width: 0.8, color: RokColor.cardBorder })
          }
          .alignItems(HorizontalAlign.Start)
          .width('100%')
        }
        .width('100%')
        .padding({
          left: 16,
          right: 16,
          bottom: Math.max(28, this.ui.avoidBottomVp + 16)
        })
      }
      .align(Alignment.Top)
      .edgeEffect(EdgeEffect.Spring)
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(RokColor.bgPrimary)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
