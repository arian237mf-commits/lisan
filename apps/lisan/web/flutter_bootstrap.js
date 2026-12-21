{{flutter_js}}
{{flutter_build_config}}

if (window.lisanPortable) {
  _flutter.buildConfig.builds[0].mainJsPath = window.lisanPortable;
} else {
  const offlineWarning = () => document.getElementById('storage-alert').hidden = false;
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('./offline.js').catch(offlineWarning);
  } else {
    offlineWarning();
  }
}
_flutter.loader.load({
  config: {fontFallbackBaseUrl: new URL('assets/fonts/', document.baseURI).href}
}).catch(() => startupError());
