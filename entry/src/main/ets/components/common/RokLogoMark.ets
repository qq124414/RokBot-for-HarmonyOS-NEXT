// Exact 1:1 vector RokBotLogo (1024x1024 logical design box) backed by GPU-cached app.media.rok_logo SVG resource.

@ComponentV2({ freezeWhenInactive: true })
export struct RokLogoMark {
  @Param logoSize: number = 56;

  build() {
    Image($r('app.media.rok_logo'))
      .width(this.logoSize)
      .height(this.logoSize)
      .objectFit(ImageFit.Contain)
      .draggable(false)
  }
}
