// Loaded only in the single-file demo. The normal hosted app uses native fetch.
(async function launch(files) {
  if (typeof DecompressionStream === 'undefined') {
    startupError('برای باز کردن این نسخه، فایل را در مرورگر به‌روز Chrome، Edge، Firefox یا Safari باز کنید.');
    return;
  }
  async function unpack(name) {
    const packed = atob(files[name]);
    const buffer = new Uint8Array(packed.length);
    for (let i = 0; i < packed.length; i++) buffer[i] = packed.charCodeAt(i);
    const stream = new Blob([buffer]).stream().pipeThrough(new DecompressionStream('gzip'));
    return new Response(stream).arrayBuffer();
  }
  async function scriptURL(name) {
    const source = await unpack(name);
    delete files[name];
    return URL.createObjectURL(new Blob([source], {type:'text/javascript'}));
  }

  const assets = new URL('assets/', document.baseURI).href;
  const assetKey = value => {
    const url = new URL(value instanceof Request ? value.url : value, document.baseURI);
    if (!url.href.startsWith(assets)) return null;
    return 'assets/' + decodeURIComponent(url.pathname.slice(new URL(assets).pathname.length));
  };
  const fetchDefault = window.fetch.bind(window);
  window.fetch = async (value, options) => {
    const key = assetKey(value);
    if (!key) return fetchDefault(value, options);
    if (!Object.hasOwn(files, key)) return new Response(null, {status:404});
    const mime = key.endsWith('.json') ? 'application/json' : 'application/octet-stream';
    return new Response(await unpack(key), {headers:{'Content-Type':mime}});
  };
  // Worklet modules are loaded directly by the Web Audio API, outside fetch.
  if (typeof Worklet !== 'undefined') {
    const addModule = Worklet.prototype.addModule;
    Worklet.prototype.addModule = async function (url, options) {
      const key = assetKey(url);
      if (!key || !key.endsWith('.worklet.js') || !Object.hasOwn(files, key)) {
        return addModule.call(this, url, options);
      }
      const local = URL.createObjectURL(new Blob([await unpack(key)], {type:'text/javascript'}));
      try { return await addModule.call(this, local, options); }
      finally { URL.revokeObjectURL(local); }
    };
  }

  const kitURL = await scriptURL('canvaskit/canvaskit.js');
  const kit = await import(kitURL);
  const wasmBinary = await unpack('canvaskit/canvaskit.wasm');
  const module = await WebAssembly.compile(wasmBinary);
  window.flutterCanvasKit = await kit.default({
    instantiateWasm(imports, ready) {
      const instance = new WebAssembly.Instance(module, imports);
      ready(instance, module);
      return instance.exports;
    }
  });
  delete files['canvaskit/canvaskit.wasm'];
  window.lisanPortable = await scriptURL('main.dart.js');
  const script = document.createElement('script');
  script.src = await scriptURL('flutter_bootstrap.js');
  document.body.append(script);
})(JSON.parse(document.getElementById('bundle').textContent)).catch(error => {
  console.error(error);
  startupError('اجرا ممکن نشد. فایل کامل را دانلود کنید و با مرورگر به‌روز باز کنید. پیش‌نمایش فایل کافی نیست.');
});
document.getElementById('bundle').remove();
