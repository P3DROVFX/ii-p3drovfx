pragma Singleton

import QtQuick
import Quickshell
import qs
import qs.modules.common
import qs.modules.common.functions

// Compatibility-first facade. Touch gestures keep their public API while the
// Search consumes this shell-wide registry as its single action source.
Singleton {
    id: root
    function keywordsFor(action) {
        const base = [action.id, action.name.toLowerCase()];
        const extras = {
            usage: ["app usage", "usage", "uso", "stats", "statistics", "screen time", "tempo de tela", "daily limits",
                "app limits", "limites", "battery usage", "battery history", "bateria", "energy", "digital wellbeing"],
            vitals: ["ii vitals", "vitals", "health", "saude", "saúde", "steps", "passos", "sleep", "sono", "heart rate",
                "frequencia cardiaca", "frequência cardíaca", "workouts", "treinos", "samsung health", "health connect"],
            modes: ["modes and routines", "modes & routines", "modes", "modos", "routines", "rotinas", "automation",
                "automacao", "automação", "focus mode", "work mode", "do not disturb"],
            colorPicker: ["color picker", "cor", "hex"], wallpaperSelector: ["wallpaper", "papel de parede"],
            overlay: ["overlay", "widgets"], osk: ["osk", "teclado"],
            session: ["session", "logout", "desligar"], regionOcr: ["ocr", "texto da tela"],
            screenTranslate: ["translate screen", "traduzir tela"], regionRecord: ["record", "gravar"],
            regionScreenshot: ["screenshot", "print", "snip"], localSend: ["localsend", "enviar arquivo"],
            videoEditor: ["video editor", "editar video"], notes: ["notes", "notas", "quick notes"], scratchpad: ["scratchpad"],
            clock: ["clock", "relogio", "relógio", "alarm", "alarme", "despertador", "world clock", "fuso", "timer", "temporizador", "stopwatch", "cronometro", "cronômetro", "pomodoro"],
            easyEffects: ["easyeffects", "easy effects", "equalizer", "equalizador", "eq", "audio preset", "preset", "sound effects", "efeitos"],
            mediaControls: ["media controls", "player"], barToggle: ["bar", "barra"],
            hubMode: ["hub mode", "dock", "display", "relogio", "clock", "ambient"],
            liveDraw: ["draw", "desenhar", "desenho", "sketch", "pen", "caneta", "stylus", "annotate", "anotar"],
            email: ["email", "e-mail", "gmail", "mail", "inbox", "correio"],
            calendar: ["calendar", "calendario", "calendário", "timetable", "agenda", "schedule", "events", "eventos", "horario", "horário"],
            gallery: ["gallery", "galeria", "photos", "fotos", "images", "imagens", "videos", "vídeos", "albums", "álbuns", "media", "midia", "mídia"],
            video: ["video", "videos", "vídeo", "player", "filme", "filmes", "movie", "movies", "mpv", "watch", "assistir", "série", "reprodutor"],
            music: ["ii music", "música", "musica", "youtube music", "ytmusic", "playlist", "player"],
            camera: ["camera", "câmera", "webcam", "photo", "foto", "capture", "capturar", "video", "vídeo", "record", "gravar", "selfie"],
            filemanager: ["file manager", "files", "arquivos", "gerenciador de arquivos", "explorer", "explorador", "folders", "pastas", "directories", "diretorios"],
            calculator: ["calculator", "calculadora", "calc", "math", "convert", "units", "conversor"],
            programs: ["programs", "programas", "installed apps", "apps instalados", "uninstall", "desinstalar", "remove app", "remover", "packages", "pacotes"],
            monitor: ["system monitor", "monitor do sistema", "task manager", "gerenciador de tarefas", "processes", "processos", "cpu", "processor", "processador", "memory", "memória", "ram", "gpu", "npu", "disk", "disco", "network usage", "uso de rede", "battery", "bateria", "resources", "recursos", "hardware", "fastfetch", "neofetch", "services", "serviços", "startup", "inicialização", "htop", "btop"],
            iitools: ["ii tools", "phone", "celular", "telefone", "android", "smartphone", "mirror phone", "espelhar", "scrcpy", "kde connect", "webcam", "phone apps", "apps do celular", "phone photos", "fotos do celular", "contacts", "contatos"],
            weather: ["weather", "clima", "tempo", "previsao", "previsão", "forecast", "chuva", "rain", "air quality", "qualidade do ar"]
        };
        return base.concat(extras[action.id] ?? []);
    }

    readonly property var extraActions: [
        {
            id: "notes",
            name: "Notes",
            icon: "note_stack",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-notes.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-notes.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-notes-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-notes-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-notes-iipack.png`,
            category: "shell",
            searchable: true,
            enabled: () => true
        },
        {
            id: "clock",
            name: "Clock",
            icon: "alarm",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-clock.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-clock.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-clock-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-clock-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-clock-iipack.png`,
            category: "shell",
            searchable: true,
            enabled: () => Config.options.clockApp?.enable ?? true
        },
        { id: "easyEffects", name: "EasyEffects", icon: "graphic_eq", category: "shell", searchable: true, enabled: () => Config.options.easyEffects?.appEnable ?? true },
        {
            id: "email",
            name: "Email",
            icon: "mail",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-email.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-email.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-email-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-email-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-email-iipack.png`,
            category: "shell",
            searchable: true,
            enabled: () => Config.options.emailApp?.enable ?? true
        },
        {
            id: "calendar",
            name: "Calendar",
            icon: "calendar_month",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-calendar.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-calendar.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-calendar-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-calendar-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-calendar-iipack.png`,
            category: "shell",
            searchable: true,
            enabled: () => Config.options.calendarApp?.enable ?? true
        },
        {
            id: "gallery",
            name: "Gallery",
            icon: "photo_library",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-gallery.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-gallery.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-gallery-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-gallery-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-gallery-iipack.png`,
            category: "shell",
            searchable: true,
            enabled: () => Config.options.galleryApp?.enable ?? true
        },
        {
            id: "video",
            name: "Video",
            icon: "movie",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-video.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-video.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-video-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-video-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-video-iipack.png`,
            category: "shell",
            searchable: true,
            enabled: () => Config.options.videoApp?.enable ?? true
        },
        {
            id: "camera",
            name: "Camera",
            icon: "photo_camera",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-camera.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-camera.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-camera-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-camera-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-camera-iipack.png`,
            category: "shell",
            searchable: true,
            enabled: () => Config.options.cameraApp?.enable ?? true
        },
        {
            id: "music",
            name: "Music",
            icon: "music_note",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-music.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-music.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-music-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-music-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-music-iipack.png`,
            category: "shell",
            searchable: true,
            enabled: () => Config.options.musicApp?.enable ?? true
        },
        {
            id: "filemanager",
            name: "File Manager",
            icon: "folder_open",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-filemanager.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-filemanager.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-filemanager-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-filemanager-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-filemanager-iipack.png`,
            category: "shell",
            searchable: true,
            enabled: () => Config.options.fileManagerApp?.enable ?? true
        },
        {
            id: "texteditor",
            name: "Text Editor",
            icon: "edit_note",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-texteditor.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-texteditor.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-texteditor-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-texteditor-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-texteditor-iipack.png`,
            keywords: ["text", "editor", "markdown", "md", "notes", "write", "texto"],
            category: "shell",
            searchable: true,
            enabled: () => Config.options.textEditorApp?.enable ?? true
        },
        { id: "vitals", name: "Vitals", icon: "ecg_heart", category: "shell", searchable: true, enabled: () => Config.options.vitals?.enable ?? true },
        {
            id: "calculator",
            name: "Calculator",
            icon: "calculate",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-calculator.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-calculator.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-calculator-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-calculator-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-calculator-iipack.png`,
            category: "shell",
            searchable: true,
            enabled: () => Config.options.calculatorApp?.enable ?? true
        },
        {
            id: "programs",
            name: "Programs",
            icon: "apps",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-programs.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-programs.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-programs-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-programs-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-programs-iipack.png`,
            category: "shell",
            searchable: true,
            enabled: () => Config.options.programsApp?.enable ?? true
        },
        {
            id: "monitor",
            name: "System Monitor",
            icon: "monitoring",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-monitor.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-monitor.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-monitor-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-monitor-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-monitor-iipack.png`,
            category: "shell",
            searchable: true,
            enabled: () => Config.options.monitorApp?.enable ?? true
        },
        {
            id: "iitools",
            name: "ii tools",
            icon: "phonelink_ring",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-iitools.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-iitools.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-iitools-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-iitools-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-iitools-iipack.png`,
            category: "shell",
            searchable: true,
            enabled: () => Config.options.iiToolsApp?.enable ?? true
        },
        {
            id: "weather",
            name: "Weather",
            icon: "partly_cloudy_day",
            customLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-weather.png`,
            customLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-weather.svg")}`,
            customMonoLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-weather-mono.png`,
            customMonoLogoFallback: `file://${Quickshell.shellPath("assets/icons/ii-weather-symbolic.svg")}`,
            customIiPackLogo: `file://${FileUtils.trimFileProtocol(Directories.state)}/user/generated/apps/ii-weather-iipack.png`,
            category: "shell",
            searchable: true,
            enabled: () => Config.options.weatherApp?.enable ?? true
        }
    ]

    /// The shell's own windowed apps. Search lists them as apps rather than as actions.
    readonly property var appIds: ["notes", "clock", "easyEffects", "usage", "modes", "email", "calendar", "gallery", "video", "camera", "music", "filemanager", "texteditor", "vitals", "weather", "calculator", "programs", "monitor", "iitools"]

    function themedLogos(actionId) {
        const url = Config.appIconUrl(actionId);
        return url ? {
            themeIcon: Config.options.appIcons[actionId],
            customLogo: url,
            customLogoFallback: url,
            customMonoLogo: url,
            customMonoLogoFallback: url,
            customIiPackLogo: ""
        } : {};
    }

    readonly property var actions: TouchGestureActionRegistry.actions.concat(root.extraActions).map(action => Object.assign({}, action, root.themedLogos(action.id), {
        keywords: action.keywords ?? root.keywordsFor(action),
        app: root.appIds.includes(action.id),
        prominent: action.prominent === true,
        category: action.category ?? "shell",
        searchable: action.searchable !== false,
        enabled: action.enabled ?? (() => true)
    }))

    function actionById(actionId) {
        return actions.find(action => action.id === actionId) ?? actions[0];
    }

    function trigger(actionId, screenName) {
        if (actionId === "notes") {
            GlobalStates.openNotes();
            return;
        }
        if (actionId === "clock") {
            GlobalStates.openClockApp("");
            return;
        }
        if (actionId === "easyEffects") {
            GlobalStates.openEasyEffectsApp("");
            return;
        }
        if (actionId === "email") {
            GlobalStates.openEmailApp("");
            return;
        }
        if (actionId === "calendar") {
            GlobalStates.openCalendarApp("");
            return;
        }
        if (actionId === "gallery") {
            GlobalStates.openGalleryApp("");
            return;
        }
        if (actionId === "video") {
            GlobalStates.openVideoApp("");
            return;
        }
        if (actionId === "music") {
            GlobalStates.openMusicApp();
            return;
        }
        if (actionId === "camera") {
            GlobalStates.openCameraApp();
            return;
        }
        if (actionId === "filemanager") {
            GlobalStates.openFileManagerApp("");
            return;
        }
        if (actionId === "texteditor") {
            GlobalStates.openTextEditorApp("");
            return;
        }
        if (actionId === "vitals") {
            GlobalStates.openVitalsApp("");
            return;
        }
        if (actionId === "calculator") {
            GlobalStates.openCalculatorApp("");
            return;
        }
        if (actionId === "programs") {
            GlobalStates.openProgramsApp("");
            return;
        }
        if (actionId === "monitor") {
            GlobalStates.openMonitorApp("");
            return;
        }
        if (actionId === "iitools") {
            GlobalStates.openIiToolsApp("");
            return;
        }

        if (actionId === "weather") {
            GlobalStates.openWeatherApp("");
            return;
        }
        // Opening from search must not close an app that is already open behind it; the
        // gesture registry toggles, which is right for a swipe and wrong here.
        if (actionId === "usage" && !PanelFamily.nativeAppWindows) {
            GlobalStates.openUsageApp("");
            return;
        }
        if (actionId === "modes" && !PanelFamily.nativeAppWindows) {
            GlobalStates.openModesApp("");
            return;
        }
        TouchGestureActionRegistry.trigger(actionId, screenName);
    }
}
