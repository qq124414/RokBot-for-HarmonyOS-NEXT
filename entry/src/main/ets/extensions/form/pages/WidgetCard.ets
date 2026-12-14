import { WidgetSnapshotAgent } from '@rokbot/core/src/main/ets/types/RokTypes';

interface RouterCardActionParams {
  agentId: string;
}

interface RouterCardAction {
  action: string;
  abilityName: string;
  params: RouterCardActionParams;
}

const widgetStorage = new LocalStorage();

@Entry(widgetStorage)
@Component
struct WidgetCard {
  @LocalStorageProp('paired') paired: boolean = false;
  @LocalStorageProp('hostName') hostName: string = 'RokBot';
  @LocalStorageProp('online') online: boolean = false;
  @LocalStorageProp('totalUnread') totalUnread: number = 0;
  @LocalStorageProp('recentAgents') recentAgents: Array<WidgetSnapshotAgent> = [];

  private openAgent(agentId: string): void {
    const act: RouterCardAction = {
      action: 'router',
      abilityName: 'EntryAbility',
      params: { agentId: agentId }
    };
    postCardAction(this, act);
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(4)
          .backgroundColor(this.online ? $r('app.color.rok_success') : $r('app.color.rok_text_tertiary'))
        Text(this.hostName || 'RokBot')
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.rok_text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.totalUnread > 0) {
          Badge({
            count: this.totalUnread,
            position: BadgePosition.Right,
            style: {
              badgeSize: 16,
              fontSize: 10,
              fontWeight: FontWeight.Bold,
              badgeColor: $r('app.color.rok_blue_accent'),
              color: '#FFFFFF',
              borderWidth: 0,
              borderColor: Color.Transparent
            }
          }) {
            Row().width(16).height(16)
          }
        }
      }
      .width('100%')
      .onClick(() => this.openAgent(''))

      if (!this.paired) {
        Column({ space: 4 }) {
          Text($r('app.string.widget_connect_host'))
            .fontSize(12)
            .fontColor($r('app.color.rok_text_secondary'))
            .maxLines(2)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .onClick(() => this.openAgent(''))
      } else if (this.recentAgents.length === 0) {
        Column({ space: 4 }) {
          Text($r('app.string.widget_new_chat'))
            .fontSize(12)
            .fontColor($r('app.color.rok_text_secondary'))
            .maxLines(2)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .onClick(() => this.openAgent(''))
      } else {
        Column({ space: 5 }) {
          ForEach(this.recentAgents.slice(0, 2), (ag: WidgetSnapshotAgent) => {
            Row({ space: 8 }) {
              Stack({ alignContent: Alignment.Center }) {
                Text(ag.name.length > 0 ? ag.name.substring(0, 1).toUpperCase() : 'R')
                  .fontSize(11)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
              }
              .width(24)
              .height(24)
              .backgroundColor(ag.avatarColor.length > 0 ? ag.avatarColor : '#2563EB')
              .borderRadius(8)

              Column({ space: 1 }) {
                Text(ag.name)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.rok_text_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(ag.statusText || $r('app.string.widget_tap_chat'))
                  .fontSize(10)
                  .fontColor($r('app.color.rok_text_secondary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 5, bottom: 5 })
            .backgroundColor($r('app.color.rok_input_bg'))
            .borderRadius(10)
            .onClick(() => this.openAgent(ag.id))
          }, (ag: WidgetSnapshotAgent) => ag.id)
        }
        .width('100%')
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .padding(12)
    .backgroundColor($r('app.color.rok_card_bg'))
  }
}
