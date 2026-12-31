/* Pixel da Meta (Facebook/Instagram), só com aceite. Preencha o número do pixel abaixo para ligar.
   Antes do aceite nada é enviado à Meta. A escolha fica guardada no aparelho; window.wcCookies() abre o aviso de novo. */
(function () {
  var PIXEL_ID = '853187503995522', K = 'wc_cookies';
  if (!PIXEL_ID) return;
  var ler = function () { try { return localStorage.getItem(K) } catch (e) { return null } };
  var ligado = false;
  function ligar() {
    if (ligado) return; ligado = true;
    !function (f, b, e, v, n, t, s) { if (f.fbq) return; n = f.fbq = function () { n.callMethod ? n.callMethod.apply(n, arguments) : n.queue.push(arguments) }; if (!f._fbq) f._fbq = n; n.push = n; n.loaded = !0; n.version = '2.0'; n.queue = []; t = b.createElement(e); t.async = !0; t.src = v; s = b.getElementsByTagName(e)[0]; s.parentNode.insertBefore(t, s) }(window, document, 'script', 'https://connect.facebook.net/en_US/fbevents.js');
    fbq('init', PIXEL_ID); fbq('track', 'PageView');
    document.addEventListener('click', function (e) {
      var a = e.target.closest('a[href*="pay.kiwify"]'); if (a) fbq('track', 'InitiateCheckout');
    }, true);
  }
  function aviso() {
    if (document.getElementById('wcCk')) return;
    var d = document.createElement('div'); d.id = 'wcCk'; d.setAttribute('role', 'dialog'); d.setAttribute('aria-label', 'Aviso de cookies');
    d.style.cssText = 'position:fixed;left:12px;right:12px;bottom:12px;z-index:9999;max-width:560px;margin:auto;background:#141b2b;color:#fff;border:1px solid #33405c;border-radius:16px;padding:14px 16px;font:15px/1.45 system-ui,sans-serif;box-shadow:0 10px 40px rgba(0,0,0,.45)';
    d.innerHTML = 'Podemos usar o pixel da Meta para medir nossas visitas e anúncios? O site funciona igual se você recusar. <a href="https://wc-desenvolvimento.github.io/Curso-de-IA/privacidade.html" style="color:#9cc2ff">Privacidade</a><div style="display:flex;gap:10px;margin-top:12px"><button data-c="nao">Recusar</button><button data-c="sim">Aceitar</button></div>';
    d.querySelectorAll('button').forEach(function (b) {
      b.style.cssText = 'flex:1;min-height:44px;border-radius:11px;border:1px solid #6b7a99;background:#22304d;color:#fff;font:700 15px system-ui,sans-serif;cursor:pointer';
      b.onclick = function () { try { localStorage.setItem(K, b.dataset.c) } catch (e) {} d.remove(); if (b.dataset.c === 'sim') ligar(); else if (ligado) location.reload(); };
    });
    document.body.appendChild(d);
  }
  window.wcCookies = aviso;
  if (ler() === 'sim') ligar();
  else if (ler() !== 'nao') { if (document.body) aviso(); else document.addEventListener('DOMContentLoaded', aviso); }
})();
