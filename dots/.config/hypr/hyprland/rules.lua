-- ######## Window rules ########

-- Disable blur for xwayland context menus
hl.window_rule({match = {class = "^()$", title = "^()$" },                   no_blur = true })


-- Floating
-- Tablet Family shell tools are regular xdg toplevels, so they behave like apps on the
-- empty workspace selected by GlobalStates rather than like layer-shell overlays.
--
-- Deliberately NOT floated: they were, and the result was a shell tool sitting in a
-- centred box on an otherwise empty workspace while every real application on the same
-- workspace fills it. Tiled, they take the whole work area — which is what "open the
-- Keybinds app" should look like — and they still respect the bar's and the dock's
-- reserved edges, which a maximised floating window would have to be told about.
hl.window_rule({match = {title = "^(Open File)(.*)$" },                      center = true})
-- The notes app is a real toplevel, not a layer surface: it belongs to a workspace
-- and a click elsewhere must not dismiss it. Floated and centred so it opens as a
-- document window rather than taking over the tile layout. No size rule: the window
-- sizes itself to the screen (NotesAppWindow), and a fixed one overflowed small screens.
hl.window_rule({match = {title = "^(ii Notes)$" },                           float = true})
hl.window_rule({match = {title = "^(ii Notes)$" },                           center = true})
-- The clock app, like the notes app: a real toplevel that floats, centred. Usage, Modes
-- and EasyEffects are built from the clock's parts and open at its size, so the
-- whole-app windows read as one family.
hl.window_rule({match = {title = "^(ii Clock)$" },                           float = true})
hl.window_rule({match = {title = "^(ii Clock)$" },                           center = true})
hl.window_rule({match = {title = "^(ii EasyEffects)$" },                     float = true})
hl.window_rule({match = {title = "^(ii EasyEffects)$" },                     center = true})
hl.window_rule({match = {title = "^(ii Usage)$" },                           float = true})
hl.window_rule({match = {title = "^(ii Usage)$" },                           center = true})
hl.window_rule({match = {title = "^(ii Modes)$" },                           float = true})
hl.window_rule({match = {title = "^(ii Modes)$" },                           center = true})
hl.window_rule({match = {title = "^(ii System Health)$" },                   float = true})
hl.window_rule({match = {title = "^(ii System Health)$" },                   center = true})
hl.window_rule({match = {title = "^(ii Vitals)$" },                          float = true})
hl.window_rule({match = {title = "^(ii Vitals)$" },                          center = true})
-- The throwaway mirror the shell opens only so a phone's lockscreen can be
-- dismissed from here. It lives for a few seconds, so it must not be tiled
-- into the current layout.
hl.window_rule({match = {title = "^(ii-phone-unlock)$" },                    float = true})
hl.window_rule({match = {title = "^(ii-phone-unlock)$" },                    center = true})
-- The phone's own windows (the mirror and app windows) open floating and centred, wherever
-- they were asked for from: the controls overlay sizes them to the phone afterwards, but
-- left to it the window first lands in the tiling layout, and from some entry points stays there.
-- (Flex display, which is meant to tile, is put back by the controls overlay.)
hl.window_rule({match = {title = "^(ii-phone-mirror-)(.*)$" },              float = true})
hl.window_rule({match = {title = "^(ii-phone-mirror-)(.*)$" },              center = true})
hl.window_rule({match = {title = "^(ii-phone-app-)(.*)$" },                 float = true})
hl.window_rule({match = {title = "^(ii-phone-app-)(.*)$" },                 center = true})
-- The scrcpy window the Phone sidebar embeds. It is a real window kept exactly
-- under a cut-out in the panel's input region, which is what makes touches and
-- the keyboard reach the phone natively; the panel paints the captured picture
-- over it, so it is never actually seen and every decoration below would be
-- work thrown away. It opens on a hidden special workspace and the shell moves
-- it into place, so it never flashes through the tiling layout on the way in.
-- Off the monitor rather than on a special workspace: `silent` is not read in
-- any spelling the Lua parser accepts without complaint, so parking it there
-- pulled an empty scratchpad into view — overlay and all — on every start. The
-- offset is relative to the monitor and is not clamped, so nothing is ever seen
-- until the shell moves it under the panel's cut-out.
hl.window_rule({match = {title = "^(ii-phone-embed-)(.*)$" },               move = "9000 9000"})
hl.window_rule({match = {title = "^(ii-phone-embed-)(.*)$" },               float = true})
hl.window_rule({match = {title = "^(ii-phone-embed-)(.*)$" },               no_initial_focus = true})
hl.window_rule({match = {title = "^(ii-phone-embed-)(.*)$" },               no_anim = true})
hl.window_rule({match = {title = "^(ii-phone-embed-)(.*)$" },               no_blur = true})
hl.window_rule({match = {title = "^(ii-phone-embed-)(.*)$" },               no_shadow = true})
hl.window_rule({match = {title = "^(Open File)(.*)$" },                      float = true})
hl.window_rule({match = {title = "^(Select a File)(.*)$" },                  center = true})
hl.window_rule({match = {title = "^(Select a File)(.*)$" },                  float = true})
hl.window_rule({match = {title = "^(Choose wallpaper)(.*)$" },               center = true})
hl.window_rule({match = {title = "^(Choose wallpaper)(.*)$" },               float = true})
hl.window_rule({match = {title = "^(Choose wallpaper)(.*)$" },               size = {"(monitor_w*0.60)", "(monitor_h*0.65)"} })
hl.window_rule({match = {title = "^(Open Folder)(.*)$" },                    center = true})
hl.window_rule({match = {title = "^(Open Folder)(.*)$" },                    float = true})
hl.window_rule({match = {title = "^(Select the mod file to import)(.*)$" },  center = true}) -- Gale
hl.window_rule({match = {title = "^(Select the mod file to import)(.*)$" },  float = true})
hl.window_rule({match = {title = "^(Save As)(.*)$" },                        center = true})
hl.window_rule({match = {title = "^(Save As)(.*)$" },                        float = true})
hl.window_rule({match = {title = "^(Library)(.*)$" },                        center = true})
hl.window_rule({match = {title = "^(Library)(.*)$" },                        float = true})
hl.window_rule({match = {title = "^(File Upload)(.*)$" },                    center = true})
hl.window_rule({match = {title = "^(File Upload)(.*)$" },                    float = true})
hl.window_rule({match = {title = "^(.*)(wants to save)$" },                  center = true})
hl.window_rule({match = {title = "^(.*)(wants to save)$" },                  float = true})
hl.window_rule({match = {title = "^(.*)(wants to open)$" },                  center = true})
hl.window_rule({match = {title = "^(.*)(wants to open)$" },                  float = true})
hl.window_rule({match = {class = "^(blueberry\\.py)$" },                     float = true})
hl.window_rule({match = {class = "^(guifetch)$" },                           float = true}) -- FlafyDev/guifetch
hl.window_rule({match = {class = "^(pavucontrol)$" },                        float = true})
hl.window_rule({match = {class = "^(pavucontrol)$" },                        size = {"(monitor_w*0.45)", "(monitor_h*0.45)"} })
hl.window_rule({match = {class = "^(pavucontrol)$" },                        center = true})
hl.window_rule({match = {class = "^(org.pulseaudio.pavucontrol)$" },         float = true})
hl.window_rule({match = {class = "^(org.pulseaudio.pavucontrol)$" },         size = {"(monitor_w*0.45)", "(monitor_h*0.45)"} })
hl.window_rule({match = {class = "^(org.pulseaudio.pavucontrol)$" },         center = true})
hl.window_rule({match = {class = "^(nm-connection-editor)$" },               float = true})
hl.window_rule({match = {class = "^(nm-connection-editor)$" },               size = {"(monitor_w*0.45)", "(monitor_h*0.45)"} })
hl.window_rule({match = {class = "^(nm-connection-editor)$" },               center = true})
hl.window_rule({match = {class = ".*plasmawindowed.*" },                     float = true})
hl.window_rule({match = {class = "kcm_.*" },                                  float = true})
hl.window_rule({match = {class = ".*bluedevilwizard" },                      float = true})
hl.window_rule({match = {title = ".*Welcome.*" },                              float = true})
hl.window_rule({match = {title = ".*Settings.*" },                             float = true, no_blur = false})
hl.window_rule({match = {title = ".*Shell conflicts.*" },                    float = true})
hl.window_rule({match = {class = "org.freedesktop.impl.portal.desktop.kde" }, float = true})
hl.window_rule({match = {class = "org.freedesktop.impl.portal.desktop.kde" }, size = {"(monitor_w*0.60)", "(monitor_h*0.65)"} })
hl.window_rule({match = {class = "^(Zotero)$" },                             float = true})
hl.window_rule({match = {class = "^(Zotero)$" },                             size = {"(monitor_w*0.45)", "(monitor_h*0.45)"} })

-- Move
-- kde-material-you-colors spawns a window when changing dark/light theme. This is to make sure it doesn't interfere at all.
hl.window_rule({match = {class = "^(plasma-changeicons)$" }, float = true})
hl.window_rule({match = {class = "^(plasma-changeicons)$" }, no_initial_focus = true})
hl.window_rule({match = {class = "^(plasma-changeicons)$" }, move = {999999, 999999}})
-- stupid dolphin copy
hl.window_rule({match = {title = "^(Copying — Dolphin)$" }, move = {40, 80}})

-- Tiling
hl.window_rule({match = {class = "^dev\\.warp\\.Warp$" }, tile = true})

-- Picture-in-Picture
hl.window_rule({match = {title = "^([Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture)(.*)$" }, float = true})
hl.window_rule({match = {title = "^([Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture)(.*)$" }, keep_aspect_ratio = true})
hl.window_rule({match = {title = "^([Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture)(.*)$" }, move = {"(monitor_w*0.73)", "(monitor_h*0.72)"} })
hl.window_rule({match = {title = "^([Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture)(.*)$" }, size = {"(monitor_w*0.25)", "(monitor_h*0.25)"} })
hl.window_rule({match = {title = "^([Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture)(.*)$" }, float = true})
hl.window_rule({match = {title = "^([Pp]icture[-\\s]?[Ii]n[-\\s]?[Pp]icture)(.*)$" }, pin = true})

-- Screen sharing
hl.window_rule({match = {title = ".*is sharing (a window|your screen).*" }, float = true})
hl.window_rule({match = {title = ".*is sharing (a window|your screen).*" }, pin = true})
hl.window_rule({match = {title = ".*is sharing (a window|your screen).*" }, move = {"(monitor_w*.5-window_w*.5)", "(monitor_h-window_h-12)"} })

-- --- Tearing ---
hl.window_rule({match = {title = ".*\\.exe" }, immediate = true})
hl.window_rule({match = {title = ".*minecraft.*" }, immediate = true})
hl.window_rule({match = {class = "^(steam_app).*" }, immediate = true})

-- No shadow for tiled windows
hl.window_rule({match = {float = 0 }, no_shadow = true})

-- ######## Workspace rules ########
hl.workspace_rule({ workspace = "special:special", gaps_out = 30 })

-- ######## Layer rules ########
hl.layer_rule({ match = { namespace = ".*" }, xray = false})
hl.layer_rule({ match = { namespace = "walker" }, no_anim = true})
hl.layer_rule({ match = { namespace = "selection" }, no_anim = true})
hl.layer_rule({ match = { namespace = "overview" }, no_anim = true})
hl.layer_rule({ match = { namespace = "anyrun" }, no_anim = true})
hl.layer_rule({ match = { namespace = "indicator.*" }, no_anim = true})
hl.layer_rule({ match = { namespace = "osk" }, no_anim = true})
hl.layer_rule({ match = { namespace = "hyprpicker" }, no_anim = true})

hl.layer_rule({ match = { namespace = "noanim" }, no_anim = true})
hl.layer_rule({ match = { namespace = "gtk-layer-shell" }, blur = true})
hl.layer_rule({ match = { namespace = "gtk-layer-shell" }, ignore_alpha = 0})
hl.layer_rule({ match = { namespace = "launcher" }, blur = true})
hl.layer_rule({ match = { namespace = "launcher" }, ignore_alpha = 0.5})
hl.layer_rule({ match = { namespace = "notifications" }, blur = true})
hl.layer_rule({ match = { namespace = "notifications" }, ignore_alpha = 0.69})
hl.layer_rule({ match = { namespace = "logout_dialog" }, blur = true}) -- wlogout

-- ags
hl.layer_rule({ match = { namespace = "sideleft.*" }, animation = "slide left"})
hl.layer_rule({ match = { namespace = "sideright.*" }, animation = "slide right"})
hl.layer_rule({ match = { namespace = "session[0-9]*" }, blur = true})
hl.layer_rule({ match = { namespace = "bar[0-9]*" }, blur = true})
hl.layer_rule({ match = { namespace = "bar[0-9]*" }, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "barcorner.*" }, blur = true})
hl.layer_rule({ match = { namespace = "barcorner.*" }, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "dock[0-9]*" }, blur = true})
hl.layer_rule({ match = { namespace = "dock[0-9]*" }, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "indicator.*" }, blur = true})
hl.layer_rule({ match = { namespace = "indicator.*" }, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "overview[0-9]*" }, blur = true})
hl.layer_rule({ match = { namespace = "overview[0-9]*" }, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "cheatsheet[0-9]*" }, blur = true})
hl.layer_rule({ match = { namespace = "cheatsheet[0-9]*" }, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "sideright[0-9]*" }, blur = true})
hl.layer_rule({ match = { namespace = "sideright[0-9]*" }, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "sideleft[0-9]*" }, blur = true})
hl.layer_rule({ match = { namespace = "sideleft[0-9]*" }, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "indicator.*" }, blur = true})
hl.layer_rule({ match = { namespace = "indicator.*" }, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "osk[0-9]*" }, blur = true})
hl.layer_rule({ match = { namespace = "osk[0-9]*" }, ignore_alpha = 0.6})

-- Quickshell
-- Quickshell: illogical-impulse
hl.layer_rule({ match = { namespace = "quickshell.*" }, blur_popups = true})
hl.layer_rule({ match = { namespace = "quickshell.*" }, blur = true})
hl.layer_rule({ match = { namespace = "quickshell.*" }, ignore_alpha = 0.19})
hl.layer_rule({ match = { namespace = "quickshell.*" }, xray = false})
-- Background is a Bottom-layer wallpaper surface; compositor blur here causes double-blur
hl.layer_rule({ match = { namespace = "quickshell:background" }, blur = false})
-- Off until the shell pushes its own per-screen rule (Appearance.backgroundWidgetsRules): on for
-- see-through widgets, off on a screen whose widgets blur themselves under open windows
-- (a hard-edged patch otherwise). One namespace per screen: quickshell:backgroundWidgets:<screen>
hl.layer_rule({ match = { namespace = "quickshell:backgroundWidgets:.*" }, blur = false})
hl.layer_rule({ match = { namespace = "quickshell:workspaceBlurOverlay" }, order = -1})
hl.layer_rule({ match = { namespace = "quickshell:workspaceBlurOverlay" }, blur = true})
hl.layer_rule({ match = { namespace = "quickshell:workspaceBlurOverlay" }, ignore_alpha = 0.0})
hl.layer_rule({ match = { namespace = "quickshell:workspaceBlurOverlay" }, animation = "fade"})
hl.layer_rule({ match = { namespace = "quickshell:bar" }, animation = "slide", order = 5})
hl.layer_rule({ match = { namespace = "quickshell:actionCenter" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:cheatsheet" }, animation = "slide bottom"})
hl.layer_rule({ match = { namespace = "quickshell:notes" }, blur = true})
hl.layer_rule({ match = { namespace = "quickshell:notes" }, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "quickshell:notes" }, animation = "slide bottom"})
hl.layer_rule({ match = { namespace = "quickshell:dock" }, animation = "slide bottom"})
hl.layer_rule({ match = { namespace = "quickshell:screenCorners" }, animation = "fade", order = 10})
hl.layer_rule({ match = { namespace = "quickshell:lockWindowPusher" }, no_anim = true})
-- Lower order is drawn on top: keeps the popup over the dock, bar and corner surfaces during its slide.
hl.layer_rule({ match = { namespace = "quickshell:notificationPopup" }, animation = "fade", order = -2})
hl.layer_rule({ match = { namespace = "quickshell:idleDim" }, above_lock = 1, no_anim = true, blur = false})
hl.layer_rule({ match = { namespace = "quickshell:overlay" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:desktopMenu" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:overlay" }, ignore_alpha = 0.3})
hl.layer_rule({ match = { namespace = "quickshell:floatingNotch" }, blur = true})
hl.layer_rule({ match = { namespace = "quickshell:floatingNotch" }, ignore_alpha = 0.2})
hl.layer_rule({ match = { namespace = "quickshell:floatingNotch" }, animation = "slide"})
hl.layer_rule({ match = { namespace = "quickshell:overview" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:overview" }, blur = true})
hl.layer_rule({ match = { namespace = "quickshell:overview" }, ignore_alpha = 0.19})
hl.layer_rule({ match = { namespace = "quickshell:overview" }, xray = false})
-- overviewWindowTransition: window captures that scale with the wallpaper zoom
hl.layer_rule({ match = { namespace = "quickshell:overviewWindowTransition" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:overviewWindowTransition" }, xray = false})
hl.layer_rule({ match = { namespace = "quickshell:overviewWindowTransition" }, blur = false})
hl.layer_rule({ match = { namespace = "quickshell:overviewWindowTransition" }, ignore_alpha = 0.0})
-- editMode: a screen-sized chrome whose only opaque pixels are its toolbar and panel.
-- Under the blanket `quickshell.*` rule its shadows and translucent edges were blurred,
-- and re-blurred on every frame the toolbar or the panel moved. Blur the opaque body only.
hl.layer_rule({ match = { namespace = "quickshell:editMode" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:editMode" }, ignore_alpha = 1})

hl.layer_rule({ match = { namespace = "quickshell:osk" }, animation = "slide bottom"})
hl.layer_rule({ match = { namespace = "quickshell:polkit" }, no_anim = true})
-- Bar popups animate themselves (PopupMotion); layersIn on top of that moved them twice
hl.layer_rule({ match = { namespace = "quickshell:popup" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:popup" }, xray = false})
hl.layer_rule({ match = { namespace = "quickshell:popup" }, blur = true})
hl.layer_rule({ match = { namespace = "quickshell:popup" }, ignore_alpha = 0.5})
hl.layer_rule({ match = { namespace = "quickshell:mediaControls" }, blur = true})
hl.layer_rule({ match = { namespace = "quickshell:mediaControls" }, ignore_alpha = 0.19})
hl.layer_rule({ match = { namespace = "quickshell:onScreenDisplay" }, blur = true})
hl.layer_rule({ match = { namespace = "quickshell:onScreenDisplay" }, ignore_alpha = 0.19})
hl.layer_rule({ match = { namespace = "quickshell:.*[pP]opup" }, blur = true})
hl.layer_rule({ match = { namespace = "quickshell:.*[pP]opup" }, ignore_alpha = 0.5})
hl.layer_rule({ match = { namespace = "quickshell:reloadPopup" }, animation = "slide"})
hl.layer_rule({ match = { namespace = "quickshell:regionSelector" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:screenshot" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:session" }, blur = true})
hl.layer_rule({ match = { namespace = "quickshell:session" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:session" }, ignore_alpha = 0})
-- Alt+Tab panel: animates itself (fade + scale); blur only behind the panel, not its shadow
hl.layer_rule({ match = { namespace = "quickshell:windowSwitcher" }, blur = true})
hl.layer_rule({ match = { namespace = "quickshell:windowSwitcher" }, ignore_alpha = 0.6})
hl.layer_rule({ match = { namespace = "quickshell:windowSwitcher" }, no_anim = true})
-- Alt+Tab's peek covers the screen under the island and the switcher panel, never over them
-- (in the overlay level, order 1 is drawn beneath the default 0). Named outside quickshell.*
-- so that blur rule misses it: blur under a fading peek pops off at the end of the fade.
hl.layer_rule({ match = { namespace = "ii-alt-tab-peek" }, no_anim = true})
hl.layer_rule({ match = { namespace = "ii-alt-tab-peek" }, order = 1})
-- The invisible surface that takes a click outside the switcher while a search waits with Alt
-- up, under the island and the panel in the same way.
hl.layer_rule({ match = { namespace = "ii-alt-tab-catcher" }, no_anim = true})
hl.layer_rule({ match = { namespace = "ii-alt-tab-catcher" }, order = 1})
-- The shell slides the sidebars itself (Appearance.animation.sidebarSlide), so the wallpaper
-- parallax can follow the same curve; a compositor slide on top would move them twice.
hl.layer_rule({ match = { namespace = "quickshell:sidebarRight" }, no_anim = true, order = 5})
hl.layer_rule({ match = { namespace = "quickshell:sidebarLeft" }, no_anim = true, order = 5})
-- The control center drops itself from the bar (and stays mapped, empty, while closed).
hl.layer_rule({ match = { namespace = "quickshell:controlCenter" }, no_anim = true})
-- Tablet shade. Compositor blur is deliberately off: a layer rule can only switch blur on or
-- off, and its strength is the layer's own fade alpha, which the client cannot drive per frame.
-- The shade blurs a frozen screencopy of the desktop itself so the strength can follow the drag.
hl.layer_rule({ match = { namespace = "quickshell:tabletShade" }, blur = false})
hl.layer_rule({ match = { namespace = "quickshell:tabletShade" }, no_anim = true})
-- App drawer, same reasoning: the shell's `ignore_alpha` rule makes compositor blur a
-- threshold, so it snapped in part-way through the open animation instead of ramping. The
-- drawer blurs its own frozen screencopy so the strength can follow the gesture.
hl.layer_rule({ match = { namespace = "quickshell:tabletAppDrawer" }, blur = false})
-- Recents animates itself: the app shrinks into its card and grows back into its window.
-- Without this the compositor ran its own close animation on the unmap, over a last frame
-- that is the app at full size — so every exit ended looking like the app had closed.
-- Blur is off for the same reason as the drawer: the surface draws its own backdrop.
hl.layer_rule({ match = { namespace = "quickshell:tabletRecents" }, blur = false})
hl.layer_rule({ match = { namespace = "quickshell:tabletRecents" }, no_anim = true})
-- Live draw is ink on transparency: there is no surface of its own for a blur to sit
-- behind, and the strokes that are opaque cover whatever it would have blurred. The
-- blanket `quickshell.*` rule above would otherwise run a full-screen blur pass for as
-- long as a drawing is on the workspace.
hl.layer_rule({ match = { namespace = "quickshell:tabletLiveDraw" }, blur = false})
hl.layer_rule({ match = { namespace = "quickshell:tabletLiveDraw" }, no_anim = true})
-- The desktop's live draw, same reasoning; and above every other overlay (lower order is
-- drawn on top), since annotating the screen means annotating the island and the OSK too.
hl.layer_rule({ match = { namespace = "quickshell:liveDraw" }, blur = false})
hl.layer_rule({ match = { namespace = "quickshell:liveDraw" }, no_anim = true, order = -5})
hl.layer_rule({ match = { namespace = "quickshell:verticalBar" }, animation = "slide", order = 5})
hl.layer_rule({ match = { namespace = "quickshell:osk" }, order = -1})
-- Quickshell: waffles
hl.layer_rule({ match = { namespace = "quickshell:wallpaperSelector" }, animation = "slide top"})
hl.layer_rule({ match = { namespace = "quickshell:wNotificationCenter" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:wOnScreenDisplay" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:onScreenDisplay" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:wStartMenu" }, no_anim = true})
hl.layer_rule({ match = { namespace = "quickshell:wTaskView" }, ignore_alpha = 0})
hl.layer_rule({ match = { namespace = "quickshell:wTaskView" }, no_anim = true})

-- Launchers need to be FAST
hl.layer_rule({ match = { namespace = "gtk4-layer-shell" }, no_anim = true})
