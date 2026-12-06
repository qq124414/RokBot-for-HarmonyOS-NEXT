import { common } from '@kit.AbilityKit';
import { curves, matrix4 } from '@kit.ArkUI';
import { fileUri } from '@kit.CoreFileKit';
import { TranscriptAttachment } from '@rokbot/core';
import { RokAppStore } from '../../state/RokAppStore';
import { RokUiStateV2 } from '../../state/RokUiStateV2';
import { RBL } from '../../theme/RokLocalize';
import { RokHarmonyEffects } from '../../theme/RokHarmonyEffects';
import {
  openAttachmentGalleryInHarmonySystemPreview,
  openAttachmentInHarmonySystemPreview,
  resolveAttachmentToLocalStaging,
  saveAttachmentImageToGallery,
  saveTranscriptAttachmentToSystemFiles
} from './AttachmentActionHelper';
import { RokHarmonyShareSession, RokKnockSharePayload } from './RokHarmonyShareController';

@ComponentV2
export struct TranscriptImagePreviewOverlay {
  @Param open: boolean = false;
  @Param sessionSeq: number = 0;
  @Param agentId: string = '';
  @Param initialSrc: string = '';
  @Param title: string = '';
  @Param attachment: TranscriptAttachment | null = null;
  @Param galleryItems: Array<TranscriptAttachment> = [];
  @Param gallerySources: Array<string> = [];
  @Param activeIndex: number = 0;
  @Event onClose: () => void = () => {};

  @Local ui: RokUiStateV2 = RokUiStateV2.connect();
  @Local liveSrc: string = '';
  @Local previewImageScale: number = 1.0;
  @Local previewImageOffsetX: number = 0;
  @Local previewImageOffsetY: number = 0;
  @Local previewImageMatrix: matrix4.Matrix4Transit = matrix4.identity();

  private previewStageEpoch: number = 0;
  private previewImageBaseScale: number = 1.0;
  private previewImageFocalX: number = 0;
  private previewImageFocalY: number = 0;
  private previewTouchStartX: number = 0;
  private previewTouchStartY: number = 0;
  private previewPanOriginX: number = 0;
  private previewPanOriginY: number = 0;
  private previewMultiTouchActive: boolean = false;
  private readonly store: RokAppStore = RokAppStore.getInstance();
  private readonly shareSession: RokHarmonyShareSession = new RokHarmonyShareSession();

  aboutToAppear(): void {
    this.syncSessionState();
  }

  aboutToDisappear(): void {
    this.shareSession.unbind();
    this.previewStageEpoch += 1;
  }

  @Monitor('open', 'sessionSeq', 'initialSrc')
  onSessionChanged(): void {
    this.syncSessionState();
  }

  private resetTransformState(): void {
    this.previewImageScale = 1.0;
    this.previewImageBaseScale = 1.0;
    this.previewImageFocalX = 0;
    this.previewImageFocalY = 0;
    this.previewImageOffsetX = 0;
    this.previewImageOffsetY = 0;
    this.previewMultiTouchActive = false;
    this.previewImageMatrix = matrix4.identity();
  }

  private syncSessionState(): void {
    if (!this.open || this.initialSrc.length === 0) {
      this.shareSession.unbind();
      this.previewStageEpoch += 1;
      this.resetTransformState();
      return;
    }
    const epoch = ++this.previewStageEpoch;
    this.liveSrc = this.initialSrc;
    this.resetTransformState();
    this.shareSession.bind(async (): Promise<RokKnockSharePayload | null> => {
      const target = this.attachment;
      if (target === null) {
        return null;
      }
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const localPath = await resolveAttachmentToLocalStaging(ctx, this.store, this.agentId, target, this.liveSrc, '');
      if (localPath.length === 0) {
        return null;
      }
      return {
        localFilePath: localPath,
        title: target.name || 'image',
        mimeType: target.mimeType || 'image/jpeg'
      };
    });
    if (!this.initialSrc.startsWith('file://') && this.attachment !== null) {
      try {
        const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
        const target = this.attachment;
        void resolveAttachmentToLocalStaging(ctx, this.store, this.agentId, target, this.initialSrc, '')
          .then((localPath: string) => {
            if (epoch !== this.previewStageEpoch || !this.open || localPath.length === 0) {
              return;
            }
            try {
              const uri = fileUri.getUriFromPath(localPath);
              if (uri.length > 0) {
                this.liveSrc = uri;
              }
            } catch {}
          })
          .catch(() => {});
      } catch {}
    }
  }

  private syncPreviewMatrix(): void {
    const maxPanVp = Math.max(0, (this.previewImageScale - 1.0) * 180);
    if (this.previewImageOffsetX > maxPanVp) this.previewImageOffsetX = maxPanVp;
    if (this.previewImageOffsetX < -maxPanVp) this.previewImageOffsetX = -maxPanVp;
    const maxPanYVp = Math.max(0, (this.previewImageScale - 1.0) * 280);
    if (this.previewImageOffsetY > maxPanYVp) this.previewImageOffsetY = maxPanYVp;
    if (this.previewImageOffsetY < -maxPanYVp) this.previewImageOffsetY = -maxPanYVp;
    this.previewImageMatrix = matrix4.identity()
      .scale({
        x: this.previewImageScale,
        y: this.previewImageScale,
        centerX: this.previewImageFocalX,
        centerY: this.previewImageFocalY
      })
      .translate({
        x: this.getUIContext().vp2px(this.previewImageOffsetX),
        y: this.getUIContext().vp2px(this.previewImageOffsetY)
      });
  }

  private dismissViewer(): void {
    this.shareSession.unbind();
    this.previewStageEpoch += 1;
    this.resetTransformState();
    this.onClose();
  }

  build() {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        Text(this.title.length > 0 ? this.title : RBL($r('app.string.image_preview')))
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Button(RBL($r('app.string.system_view')))
          .height(34)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .backgroundColor('#33FFFFFF')
          .borderRadius(17)
          .clickEffect(RokHarmonyEffects.tactileLight())
          .onClick(() => {
            const target = this.attachment;
            const src = this.liveSrc;
            const aid = this.agentId;
            const items = this.galleryItems.slice();
            const srcs = this.gallerySources.slice();
            const idx = this.activeIndex;
            this.dismissViewer();
            const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
            if (items.length > 1) {
              void openAttachmentGalleryInHarmonySystemPreview(ctx, this.getUIContext(), this.store, aid, items, srcs, idx);
            } else if (target !== null) {
              void openAttachmentInHarmonySystemPreview(ctx, this.getUIContext(), this.store, aid, target, src, '');
            }
          })

        SaveButton({
          icon: SaveIconStyle.FULL_FILLED,
          text: SaveDescription.DOWNLOAD,
          buttonType: ButtonType.Capsule
        })
          .fontSize(13)
          .fontWeight(FontWeight.Bold)
          .fontColor('#141414')
          .iconColor('#141414')
          .backgroundColor('#FFFFFF')
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .onClick((_event: ClickEvent, result: SaveButtonOnClickResult) => {
            const target = this.attachment;
            if (target !== null) {
              const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
              if (result === SaveButtonOnClickResult.SUCCESS) {
                void saveAttachmentImageToGallery(ctx, this.getUIContext(), this.store, this.agentId, target, this.liveSrc);
              } else {
                void saveTranscriptAttachmentToSystemFiles(ctx, this.getUIContext(), this.store, this.agentId, target, this.liveSrc, '');
              }
            }
          })

        Row() {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(17)
            .fontColor(['#FFFFFF'])
        }
        .width(34)
        .height(34)
        .justifyContent(FlexAlign.Center)
        .backgroundColor('#33FFFFFF')
        .borderRadius(17)
        .clickEffect(RokHarmonyEffects.tactileLight())
        .onClick(() => {
          this.dismissViewer();
        })
      }
      .width('100%')
      .padding({
        left: 16,
        right: 16,
        top: Math.max(16, this.ui.avoidTopVp + 10),
        bottom: 10
      })

      Stack({ alignContent: Alignment.Center }) {
        Image(this.liveSrc)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .orientation(ImageRotateOrientation.AUTO)
          .interpolation(ImageInterpolation.High)
          .dynamicRangeMode(DynamicRangeMode.HIGH)
          .enableAnalyzer(this.previewImageScale <= 1.05)
          .autoResize(false)
          .syncLoad(false)
          .draggable(false)
          .transform(this.previewImageMatrix)
          .animation({ curve: curves.springMotion(0.28, 0.86) })
          .onError(() => {
            const target = this.attachment;
            const src = this.liveSrc;
            const aid = this.agentId;
            if (target !== null && this.open) {
              this.dismissViewer();
              const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
              void openAttachmentInHarmonySystemPreview(ctx, this.getUIContext(), this.store, aid, target, src, '');
            }
          })
      }
      .width('100%')
      .layoutWeight(1)
      .clip(true)
      .padding({ bottom: Math.max(16, this.ui.avoidBottomVp + 12) })
      .onTouch((event: TouchEvent) => {
        if (event.touches.length > 1) {
          this.previewMultiTouchActive = true;
          return;
        }
        if (event.type === TouchType.Down && event.touches.length === 1) {
          this.previewMultiTouchActive = false;
          this.previewTouchStartX = event.touches[0].x;
          this.previewTouchStartY = event.touches[0].y;
          this.previewPanOriginX = this.previewImageOffsetX;
          this.previewPanOriginY = this.previewImageOffsetY;
        } else if (event.type === TouchType.Move && event.touches.length === 1 &&
          !this.previewMultiTouchActive && this.previewImageScale > 1.05) {
          const dx = event.touches[0].x - this.previewTouchStartX;
          const dy = event.touches[0].y - this.previewTouchStartY;
          this.previewImageOffsetX = this.previewPanOriginX + dx / this.previewImageScale;
          this.previewImageOffsetY = this.previewPanOriginY + dy / this.previewImageScale;
          this.syncPreviewMatrix();
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          if (event.touches.length <= 1) {
            this.previewMultiTouchActive = false;
          }
        }
      })
      .gesture(
        GestureGroup(GestureMode.Parallel,
          PinchGesture({ fingers: 2 })
            .onActionStart((event: GestureEvent) => {
              this.previewImageBaseScale = this.previewImageScale;
              this.previewImageFocalX = this.getUIContext().vp2px(event.pinchCenterX);
              this.previewImageFocalY = this.getUIContext().vp2px(event.pinchCenterY);
            })
            .onActionUpdate((event: GestureEvent) => {
              const next = Math.max(1.0, Math.min(4.5, this.previewImageBaseScale * event.scale));
              this.previewImageScale = next;
              this.syncPreviewMatrix();
            })
            .onActionEnd(() => {
              if (this.previewImageScale < 1.05) {
                this.resetTransformState();
              }
              this.previewImageBaseScale = this.previewImageScale;
            }),
          SwipeGesture({ direction: SwipeDirection.Vertical })
            .onAction(() => {
              if (this.previewImageScale <= 1.05) {
                this.dismissViewer();
              }
            }),
          GestureGroup(GestureMode.Exclusive,
            TapGesture({ count: 2 })
              .onAction((event: GestureEvent) => {
                if (this.previewImageScale > 1.2) {
                  this.resetTransformState();
                } else {
                  this.previewImageScale = 2.5;
                  this.previewImageBaseScale = 2.5;
                  this.previewImageFocalX = event.fingerList.length > 0 ? this.getUIContext().vp2px(event.fingerList[0].localX) : 0;
                  this.previewImageFocalY = event.fingerList.length > 0 ? this.getUIContext().vp2px(event.fingerList[0].localY) : 0;
                  this.previewImageOffsetX = 0;
                  this.previewImageOffsetY = 0;
                  this.syncPreviewMatrix();
                }
              }),
            TapGesture({ count: 1 })
              .onAction(() => {
                if (this.previewImageScale <= 1.05) {
                  this.dismissViewer();
                }
              })
          )
        )
      )
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F508090C')
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
