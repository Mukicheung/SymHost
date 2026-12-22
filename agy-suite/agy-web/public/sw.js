'use strict';

// 极简直通 Service Worker：满足 Android / 鸿蒙 / 桌面浏览器独立全屏 PWA 安装条件，
// 同时对鉴权会话、SSE 与 Connect 流式请求保持 100% 实时网络直通不误缓存。
self.addEventListener('install', function () {
  self.skipWaiting();
});

self.addEventListener('activate', function (event) {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('fetch', function (event) {
  if (event.request.method !== 'GET') return;
  event.respondWith(fetch(event.request));
});
