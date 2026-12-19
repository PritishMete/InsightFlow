# Workspace Overview web refraction

The authenticated Overview hero is rendered by `ManagementShell._buildFigmaWorkspaceOverview` on desktop and `_figmaResponsiveOverview` on tablet and mobile. The public `PreviewWorkspace` is a separate, read-only route.

Both Overview trees use `OverviewRefractionViewport`. It captures the Flutter-painted viewport background with a `RepaintBoundary`, then places the shader paint in the viewport stack behind the scrolling foreground. The hero remains in the foreground, so its text, buttons, authentication state, navigation, and layout stay in their original widget tree. A `GlobalKey` marks its bounds. Scroll notifications update only the lens rectangle through a `ValueNotifier`; they do not recapture or rebuild the full management page.

The capture updates when its logical size, enabled state, or background revision changes. The image uses the browser device pixel ratio, capped at 2 for texture and memory cost. The shader receives the captured image size, logical viewport size, panel origin and independent x/y scale factors. Replaced images are disposed after a frame. A new image creates a new `CustomPaint` node because Flutter Web otherwise retained an out-of-date texture binding after resize.

The GLSL shader computes rounded-rectangle signed distance, a bounded surface normal, and an edge-weighted UV displacement. It samples the captured pixels and blends a light tint and specular edge highlight. This is a custom Flutter Web approximation, not Apple's native Liquid Glass material. The subtle grid on the authenticated Overview is a Flutter-painted backdrop behind the glass, not a pattern drawn inside the panel or a replacement for refraction.

Only Flutter-rendered content inside the capture boundary can be sampled. Browser DOM overlays, Office.js surfaces, or cross-origin iframes are outside this capture architecture. The GitHub Pages preview exercises the same renderer but does not provide authenticated management data. The production workflow runs only from `main`; this feature branch must stay unmerged until an authorized authenticated production build can be inspected in a real browser.
