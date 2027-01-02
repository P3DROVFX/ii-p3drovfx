pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import "../../common/functions/lock_faces.js" as LockFaces
import "../../common/functions/lock_layout.js" as LockLayout
import "../../common/functions/lock_subject.js" as Subject

/**
 * The wallpaper under a lock style, as textures and the maps that put them on the screen.
 *
 * Nothing is recomputed from config: like DepthPlaneChain, the numbers come from the screen's own
 * WallpaperImage (size, zoom, parallax, framing), so a copy drawn with them lands on the
 * wallpaper's pixels. The picture shares the wallpaper's decode through the pixmap cache.
 * Without a plane (the Settings app) the picture is fitted to this item.
 */
Item {
    id: root

    property string screenName: ""
    // Decode only what the style draws.
    property bool wantsPicture: false
    property bool wantsSubject: false
    // Where the subject is, without its picture.
    property bool mapsOnly: false

    readonly property var plane: DepthEffect.planes[root.screenName] ?? null
    readonly property var background: Config.options.background
    // The lock can have a picture of its own, which nothing frames or cuts out.
    readonly property string lockPath: {
        if (root.plane)
            return root.plane.useSeparateLockscreenWallpaper && root.plane.lockscreenWallpaperPath !== root.plane.wallpaperPath
                ? String(root.plane.lockscreenWallpaperPath ?? "") : "";
        return root.background.useSeparateLockscreenWallpaper ? String(root.background.lockscreenWallpaperPath || "") : "";
    }
    readonly property bool separate: root.lockPath !== ""
    // A picture is there to copy. A video is not: the style leaves a hole, and the wallpaper's
    // own window plays it there.
    readonly property bool still: root.source !== "" && picture.status === Image.Ready
    readonly property string source: {
        const plane = root.plane;
        if (root.background.useWallpaperEngine || plane?.wallpaperSafetyTriggered)
            return "";
        if (root.separate)
            return Wallpapers.isVideoFile(root.lockPath.toLowerCase()) ? "" : root.lockPath;
        if (!plane)
            return String(root.background.thumbnailPath || root.background.wallpaperPath || "");
        return plane.wallpaperIsVideo || plane.shellVideoPath !== "" ? "" : String(plane.committedWallpaperSource);
    }

    // ── Maps ────────────────────────────────────────────────────────────────
    readonly property size pictureSize: Qt.size(
        root.cutout && !root.wantsPicture ? root.cutout.sourceWidth : picture.implicitWidth,
        root.cutout && !root.wantsPicture ? root.cutout.sourceHeight : picture.implicitHeight)
    // Texture coordinates of the picture to this item.
    readonly property var screenFromPicture: {
        const size = root.pictureSize;
        const content = root.plane?.depthContentItem ?? null;
        if (!content)
            return Subject.cover(size.width, size.height, root.width, root.height);
        const shift = root.plane.depthParallaxTranslate;
        const zoom = content.contentScale;
        let m = Subject.mul(Subject.move(content.x + shift.x, content.y + shift.y),
            Subject.grow(zoom, zoom, content.width / 2, content.height / 2));
        if (root.separate)
            return Subject.mul(m, Subject.cover(size.width, size.height, content.width, content.height));
        const framed = root.plane.depthFramedItem;
        m = Subject.mul(m, Subject.move(framed.x, framed.y));
        if (root.plane.framed) {
            m = Subject.mul(m, Subject.grow(framed.frame.scaleX, framed.frame.scaleY, framed.width / 2, framed.height / 2));
            m = Subject.mul(m, Subject.turn(framed.rotation, framed.width / 2, framed.height / 2));
        }
        return Subject.mul(m, Subject.cover(size.width, size.height, framed.width, framed.height));
    }
    // Its frame on the screen.
    readonly property var pictureFrame: Subject.frame(root.screenFromPicture, 0, 0, 1, 1)

    // ── The subject ─────────────────────────────────────────────────────────
    readonly property var cutout: {
        if (!root.wantsSubject || root.separate || root.source === "")
            return null;
        const found = DepthEffect.cutoutFor(root.source);
        return found && !found.empty && found.png ? found : null;
    }
    // The wallpaper's own layer asks for its cutout. Without one, this copy has to.
    readonly property string asked: root.wantsSubject && !root.plane && !root.separate ? root.source : ""
    onAskedChanged: DepthEffect.want("lock preview", root.asked)
    Component.onDestruction: if (root.asked !== "") DepthEffect.want("lock preview", "")
    readonly property bool hasSubject: root.cutout !== null && subject.status === Image.Ready
    readonly property var cutoutFromPicture: {
        const c = root.cutout;
        return c ? [c.sourceWidth / c.width, 0, 0, c.sourceHeight / c.height, -c.x / c.width, -c.y / c.height] : Subject.IDENTITY;
    }
    readonly property var cutoutFromScreen: Subject.mul(root.cutoutFromPicture, Subject.invert(root.screenFromPicture))
    readonly property var subjectFrame: {
        const c = root.cutout;
        return c ? Subject.frame(root.screenFromPicture, c.x / c.sourceWidth, c.y / c.sourceHeight,
            c.width / c.sourceWidth, c.height / c.sourceHeight) : null;
    }
    // Its head is inside the picture, not cut by its edge.
    readonly property bool headFree: root.cutout !== null && root.cutout.y > root.cutout.sourceHeight * 0.01

    // How a clock face can stand behind the subject (lock_subject.js), or null: then it stays
    // whole, in front. A portrait screen has no room to step aside.
    function standFor(face, art, metrics) {
        if (!root.cutout || LockFaces.isLine(face))
            return null;
        const found = Subject.stand(DepthEffect.profileFor(root.cutout), root.cutoutFromScreen,
            LockLayout.clockStand(root.width, root.height, metrics, face, art), root.width, 72 * metrics.s);
        return metrics.tall && found?.side ? null : found;
    }

    readonly property alias pictureItem: picture
    readonly property alias subjectItem: subject

    function matrix(m) {
        return Qt.matrix4x4(m[0], m[2], 0, m[4], m[1], m[3], 0, m[5], 0, 0, 1, 0, 0, 0, 0, 1);
    }

    Image {
        id: picture
        visible: false
        source: root.wantsPicture ? root.source : ""
        // As the plane asks for it, so both share one decode.
        sourceSize: {
            const plane = root.plane;
            if (!plane)
                return Qt.size(Math.round(root.width), Math.round(root.height));
            if (!root.separate)
                return plane.stableDecodeSize;
            return root.background.scaleLargeWallpapers
                ? Qt.size(Math.round(plane.screen.width * plane.preferredWallpaperScale), Math.round(plane.screen.height * plane.preferredWallpaperScale))
                : Qt.size(-1, -1);
        }
        fillMode: Image.PreserveAspectCrop
        mipmap: root.plane ? !root.plane.decodeCapped : true
        cache: true
        asynchronous: true
    }

    Image {
        id: subject
        readonly property real ratio: {
            const decode = root.plane?.stableDecodeSize.width ?? 0;
            return root.cutout && decode > 0 ? Math.min(1, decode / root.cutout.sourceWidth) : 1;
        }
        visible: false
        source: root.cutout && !root.mapsOnly ? "file://" + root.cutout.png : ""
        sourceSize: root.cutout && subject.ratio < 1
            ? Qt.size(Math.round(root.cutout.width * subject.ratio), Math.round(root.cutout.height * subject.ratio))
            : Qt.size(-1, -1)
        mipmap: root.plane ? !root.plane.decodeCapped : true
        cache: false
        asynchronous: true
    }
}
