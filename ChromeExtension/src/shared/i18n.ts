export interface Strings {
  connected: string;
  notPaired: string;
  offline: string;
  pairNow: string;
  pairingWait: string;
  openMacApp: string;
  autoIntercept: string;
  autoInterceptSub: string;
  presetLabel: string;
  soft: string;
  balanced: string;
  strong: string;
  customPreset: string;
  noneCustom: string;
  dropTitle: string;
  dropSub: string;
  copies: string;
  recent: string;
  noRecent: string;
  clear: string;
  allSites: string;
  processing: string;
  uploading: string;
  verifying: string;
  done: string;
  uploadOriginal: string;
  tooLargeMsg: string;
  macOfflineVideoMsg: string;
  offlineImageNote: string;
  metadataSynced: string;
  metaClean: string;
  metaIPhone: string;
  tokenPlaceholder: string;
  saveToken: string;
}

const RU: Strings = {
  connected: 'Подключено к Refract',
  notPaired: 'Требуется подключение',
  offline: 'Refract на Mac не запущен',
  pairNow: 'Подключить в 1 клик',
  pairingWait: 'Подтвердите в окне Refract…',
  openMacApp: 'Открыть Refract',
  autoIntercept: 'Перехват загрузок',
  autoInterceptSub: 'Автоматически уникализирует файлы перед отправкой',
  presetLabel: 'Режим уникализации',
  soft: 'Мягкий',
  balanced: 'Баланс',
  strong: 'Сильный',
  customPreset: 'Свой пресет с Mac',
  noneCustom: 'Встроенный',
  dropTitle: 'Перетащите видео или фото',
  dropSub: 'Обработка локально через Refract для Mac',
  copies: 'Копии',
  recent: 'Недавние',
  noRecent: 'Обработанные файлы появятся здесь',
  clear: 'Очистить',
  allSites: 'Все сайты',
  processing: 'Уникализация через Refract…',
  uploading: 'Передача в Refract…',
  verifying: 'Проверка отпечатка…',
  done: 'Готово — загружаем уникальную копию',
  uploadOriginal: 'Загрузить оригинал',
  tooLargeMsg: 'Файл > 300 МБ — для скорости лучше обработать прямо в Refract для Mac',
  macOfflineVideoMsg: 'Для видео нужен запущенный Refract на Mac',
  offlineImageNote: 'Офлайн-режим: фото обработано локально в браузере',
  metadataSynced: 'Метаданные Mac',
  metaClean: 'Чистый',
  metaIPhone: 'iPhone',
  tokenPlaceholder: 'Или вставьте токен вручную…',
  saveToken: 'Сохранить',
};

const EN: Strings = {
  connected: 'Connected to Refract',
  notPaired: 'Pairing Required',
  offline: 'Refract for Mac is offline',
  pairNow: 'Pair in 1 Click',
  pairingWait: 'Approve in Refract on Mac…',
  openMacApp: 'Launch Refract',
  autoIntercept: 'Auto-Intercept Uploads',
  autoInterceptSub: 'Uniquifies media automatically before upload',
  presetLabel: 'Refraction Preset',
  soft: 'Soft',
  balanced: 'Balanced',
  strong: 'Strong',
  customPreset: 'Synced Mac Preset',
  noneCustom: 'Built-in',
  dropTitle: 'Drop videos or photos',
  dropSub: 'Processed locally via Refract for Mac',
  copies: 'Copies',
  recent: 'Recent',
  noRecent: 'Processed files will appear here',
  clear: 'Clear',
  allSites: 'All sites',
  processing: 'Refracting locally…',
  uploading: 'Sending to Refract…',
  verifying: 'Verifying fingerprint…',
  done: 'Ready — uploading refracted copy',
  uploadOriginal: 'Upload Original',
  tooLargeMsg: 'File > 300 MB — open directly in Refract for Mac for full speed',
  macOfflineVideoMsg: 'Launch Refract for Mac to process videos',
  offlineImageNote: 'Offline mode: image processed locally in browser',
  metadataSynced: 'Mac Metadata',
  metaClean: 'Clean',
  metaIPhone: 'iPhone',
  tokenPlaceholder: 'Or paste token manually…',
  saveToken: 'Save',
};

export function getStrings(lang: 'auto' | 'ru' | 'en' = 'auto'): Strings {
  if (lang === 'ru') return RU;
  if (lang === 'en') return EN;
  const nav = (typeof navigator !== 'undefined' ? navigator.language : 'en').toLowerCase();
  return nav.startsWith('ru') ? RU : EN;
}
