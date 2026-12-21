import Foundation
import SwiftUI

public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system
    case ru
    case en

    public var id: String { rawValue }
}

public struct L10n: Sendable {
    public let isRussian: Bool

    public init(language: AppLanguage) {
        switch language {
        case .ru:
            self.isRussian = true
        case .en:
            self.isRussian = false
        case .system:
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            self.isRussian = preferred.hasPrefix("ru")
        }
    }

    // Presets
    public var presetSoft: String { isRussian ? "Мягкий" : "Soft" }
    public var presetBalanced: String { isRussian ? "Баланс" : "Balanced" }
    public var presetStrong: String { isRussian ? "Сильный" : "Strong" }

    public var presetSoftDesc: String {
        isRussian ? "Незаметно для глаза, базовый сдвиг отпечатка" : "Virtually invisible, gentle fingerprint shift"
    }
    public var presetBalancedDesc: String {
        isRussian ? "Оптимум для Reels, TikTok и Shorts" : "Optimal balance for Reels, TikTok & Shorts"
    }
    public var presetStrongDesc: String {
        isRussian ? "Максимальный сдвиг для жёстких алгоритмов" : "Maximum signal shift for strict deduplication"
    }

    // Drop zone & Empty state
    public var dropTitle: String { isRussian ? "Перетащите видео или фото" : "Drop videos or photos here" }
    public var dropSubtitle: String {
        isRussian ? "100% локально на вашем Mac · Без ограничений по размеру" : "100% local on your Mac · No file size limits"
    }
    public var chooseFiles: String { isRussian ? "Выбрать файлы" : "Choose Files" }
    public var addMore: String { isRussian ? "Добавить" : "Add Files" }
    public var clearCompleted: String { isRussian ? "Очистить готовые" : "Clear Done" }
    public var clearAll: String { isRussian ? "Очистить всё" : "Clear All" }

    // Primary actions
    public var copiesLabel: String { isRussian ? "Копии" : "Copies" }
    public var startButton: String { isRussian ? "Уникализировать" : "Refract" }
    public var stopButton: String { isRussian ? "Остановить" : "Stop" }
    public var compareButton: String { isRussian ? "До / После" : "Compare" }
    public var showInFinder: String { isRussian ? "В Finder" : "Finder" }
    public var outputSameFolder: String { isRussian ? "Рядом с оригиналом" : "Next to original" }
    public var chooseOutputFolder: String { isRussian ? "Папка вывода…" : "Output folder…" }
    public var resetOutputFolder: String { isRussian ? "Сбросить (рядом с файлом)" : "Reset (next to source)" }

    // Metrics
    public var metricSHA: String { "SHA-256" }
    public var metricSHANew: String { isRussian ? "Новый хеш" : "New hash" }
    public var metricMetadata: String { isRussian ? "Метаданные" : "Metadata" }
    public var metricMetaClean: String { isRussian ? "Очищены" : "Stripped" }
    public var metricMetaIPhone: String { isRussian ? "Профиль iPhone" : "iPhone Profile" }
    public var metricVisual: String { isRussian ? "Для глаза" : "Visual Match" }
    public var metricShift: String { isRussian ? "Сдвиг pHash" : "pHash Shift" }
    public var lowShiftTip: String {
        isRussian ? "Статичный кадр — попробуйте режим «Сильный»" : "Static/dark frame — try Strong preset"
    }

    // Inspector
    public var inspectorTitle: String { isRussian ? "Тонкая настройка" : "Fine-Tuning" }
    public var intensity: String { isRussian ? "Интенсивность" : "Intensity" }
    public var transformsSection: String { isRussian ? "Преобразования" : "Transforms" }
    public var toggleCrop: String { isRussian ? "Микро-кроп и масштаб" : "Micro-crop & scale" }
    public var toggleRotation: String { isRussian ? "Микро-поворот" : "Micro-rotation" }
    public var toggleColor: String { isRussian ? "Цветокоррекция" : "Color & tone shift" }
    public var toggleGrain: String { isRussian ? "Органическое зерно" : "Organic film grain" }
    public var toggleSpeed: String { isRussian ? "Микро-скорость" : "Micro-speed shift" }
    public var toggleTrim: String { isRussian ? "Подрезка краёв" : "Edge micro-trim" }
    public var toggleAudio: String { isRussian ? "Аудио-отпечаток" : "Audio fingerprint" }
    public var toggleFlip: String { isRussian ? "Отзеркалить кадр" : "Horizontal mirror" }
    public var flipWarning: String {
        isRussian ? "Выключено по умолчанию, чтобы текст и субтитры не переворачивались" : "Off by default so subtitles and logos stay readable"
    }
    public var containerSection: String { isRussian ? "Контейнер и экспорт" : "Container & Export" }
    public var metadataLabel: String { isRussian ? "Метаданные" : "Metadata" }
    public var metadataClean: String { isRussian ? "Чистый файл" : "Clean Strip" }
    public var metadataIPhone: String { isRussian ? "Профиль iPhone" : "iPhone Device" }
    public var namingLabel: String { isRussian ? "Имена файлов" : "File Naming" }
    public var namingIndexed: String { isRussian ? "С индексом (_r01)" : "Indexed (_r01)" }
    public var namingCamera: String { isRussian ? "Как с камеры (IMG_)" : "Camera (IMG_)" }
    public var encoderLabel: String { isRussian ? "Кодировщик" : "Encoder" }
    public var encoderAuto: String { "Apple VideoToolbox" }
    public var encoderSoftware: String { isRussian ? "Программный (x264)" : "Software (x264)" }
    public var customPresetsSection: String { isRussian ? "Свои пресеты" : "Custom Presets" }
    public var savePresetPlaceholder: String { isRussian ? "Название пресета" : "Preset name" }
    public var savePresetButton: String { isRussian ? "Сохранить" : "Save" }
    public var resetDefaults: String { isRussian ? "Сбросить настройки" : "Reset Fine-Tuning" }

    // Chrome Bridge & Pairing
    public var bridgeTitle: String { isRussian ? "Мост Chrome" : "Chrome Bridge" }
    public var bridgeOnline: String { isRussian ? "Локальный мост активен" : "Local bridge active" }
    public var bridgeOffline: String { isRussian ? "Мост остановлен" : "Bridge stopped" }
    public var copyToken: String { isRussian ? "Скопировать токен" : "Copy Pairing Token" }
    public var copied: String { isRussian ? "Скопировано" : "Copied" }
    public var recentChromeJobs: String { isRussian ? "Недавние из Chrome" : "Recent from Chrome" }
    public var noChromeJobs: String {
        isRussian ? "Откройте расширение Refract в Chrome для авто-перехвата загрузок" : "Open Refract for Chrome to intercept uploads automatically"
    }
    public var pairingTitle: String { isRussian ? "Подключение Chrome" : "Chrome Extension Pairing" }
    public var pairingBody: String {
        isRussian
            ? "Расширение запрашивает доступ к локальному движку Refract на этом Mac. Файлы обрабатываются только локально."
            : "This Chrome extension is requesting access to your local Refract engine. All media stays strictly on this Mac."
    }
    public var allow: String { isRussian ? "Разрешить" : "Allow" }
    public var deny: String { isRussian ? "Отклонить" : "Deny" }

    // Settings
    public var settingsTitle: String { isRussian ? "Настройки" : "Settings" }
    public var languageLabel: String { isRussian ? "Язык интерфейса" : "Interface Language" }
    public var concurrencyLabel: String { isRussian ? "Параллельных видео" : "Parallel video jobs" }
    public var backgroundServiceTitle: String { isRussian ? "Фоновая служба для Chrome" : "Background Service for Chrome" }
    public var backgroundServiceSub: String {
        isRussian
            ? "Расширение продолжает работать даже после выхода (⌘Q) и перезагрузки Mac"
            : "Keeps Chrome upload interception working even after quitting Refract (⌘Q) or rebooting"
    }
    public var backgroundBadge: String { isRussian ? "Фоновая служба" : "Background Helper" }
    public var ffmpegSection: String { isRussian ? "Движок FFmpeg" : "FFmpeg Engine" }
    public var ffmpegReady: String { isRussian ? "Готов к работе" : "Ready" }
    public var ffmpegMissing: String { isRussian ? "FFmpeg не найден" : "FFmpeg not found" }
    public var copyBrewCmd: String { isRussian ? "Скопировать brew install ffmpeg" : "Copy brew install ffmpeg" }
    public var done: String { isRussian ? "Готово" : "Done" }

    // Compare
    public var originalLabel: String { isRussian ? "Оригинал" : "Original" }
    public var refractedLabel: String { "Refract" }
    public var holdToCompare: String { isRussian ? "Удерживайте для оригинала" : "Hold for Original" }
    public var copyLabel: String { isRussian ? "Копия" : "Copy" }
    public var openWindow: String { isRussian ? "Открыть Refract" : "Open Refract" }
    public var quitApp: String { isRussian ? "Завершить Refract" : "Quit Refract" }
}
