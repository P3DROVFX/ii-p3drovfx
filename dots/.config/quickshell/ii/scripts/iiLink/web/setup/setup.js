// The certificate guide, served over plain HTTP by the PC while a pairing window is open
// (docs/ios-pwa-certificado.md). It stands alone: the app itself only loads over HTTPS.
(() => {
  'use strict';

  const text = {
    en: {
      over: 'ii tools · web app',
      title: 'Connect to {name}',
      lead: 'Do this once on this iPhone or iPad. It lets Safari trust the connection to your PC.',
      safari: 'Open this page in Safari: other browsers can’t install the certificate.',
      closed: 'The PC closed this page. In the shell’s Settings, press Connect a device again and scan the new code.',
      doneTitle: 'Everything is ready',
      doneBody: 'This device trusts your PC. Open ii tools, then follow its steps to add it to the Home Screen.',
      open: 'Open ii tools',
      s1: 'Download the certificate',
      s1b: 'Safari asks to download a configuration profile. Tap Allow.',
      get: 'Download',
      s2: 'Install the profile',
      s2b: 'Open Settings, tap Profile Downloaded, near the top, and then Install.',
      s2c: 'The iPhone says “Not Signed” or “Not Verified”. That is expected: only a company Apple already knows could sign it, and your own PC made this one.',
      check: 'How to check that it is the right one',
      check1: 'On the profile’s screen, tap More Details and then the certificate, ii tools ({name}).',
      check2: 'Scroll to the end and find SHA-256, under Fingerprints. The first four pairs and the last four must match the PC’s: press Check the certificate there.',
      check3: 'Already installed it? The same details are in Settings → General → VPN & Device Management.',
      check4: 'If they are different, don’t install it: someone on this network changed the file. Always check on a Wi-Fi that isn’t yours.',
      s3: 'Turn on trust',
      s3b: 'In Settings, go to General → About → Certificate Trust Settings and turn on ii tools ({name}).',
      s4: 'Come back and test',
      s4b: 'When the test passes, ii tools opens here.',
      test: 'Test connection',
      testing: 'Testing…',
      failed: 'Not trusted yet. Check that step 3 is on and that this device is on the same Wi-Fi as the PC. Guest networks usually don’t work.',
      scope: 'The certificate is valid only for {host}. To undo it, remove the profile in Settings → General → VPN & Device Management.',
      lead_android: 'Do this once on this device. It lets Chrome trust the connection to your PC.',
      s1b_android: 'Use Chrome: Firefox doesn’t use the certificates installed on Android.',
      s2_android: 'Install the certificate',
      s2b_android: 'Open the device’s Settings and search for “CA certificate”. Choose it, tap Install anyway and pick the downloaded file, ii-tools-{name}.crt.',
      s2c_android: 'Android warns that your traffic could be seen. That is its notice for any certificate you add: this one only works for {host}.',
      check1_android: 'In Settings, search for “View security certificates”, open the User tab and tap ii tools ({name}).',
      check2_android: 'Find the SHA-256 fingerprint. On the PC’s screen, press Check the certificate: the first four pairs and the last four must match.',
      check4_android: 'If they are different, remove it: someone on this network changed the file. Always check on a Wi-Fi that isn’t yours.',
      failed_android: 'Not trusted yet. Check that the certificate is installed and that this device is on the same Wi-Fi as the PC. Guest networks usually don’t work.',
      scope_android: 'The certificate is valid only for {host}. To undo it, remove it from the User tab of the security certificates, in Settings.',
      lead_desktop: 'Do this once on this computer. It lets the browser trust the connection to your PC.',
      s1b_desktop: 'It is a small file, ii-tools-{name}.crt.',
      s2_desktop: 'Add it to the browser',
      s2b_desktop: 'Chrome or Edge: Settings → Privacy and security → Security → Manage certificates, and import it as a trusted certificate. Firefox: Settings → Privacy & Security → View Certificates → Authorities → Import, and trust it for websites.',
      s2c_desktop: 'On a Mac, for Safari: open the file in Keychain Access and set it to Always Trust.',
      check1_desktop: 'Open the certificate, ii tools ({name}), in the same list.',
      check2_desktop: 'Find the SHA-256 fingerprint. On the PC’s screen, press Check the certificate: the first four pairs and the last four must match.',
      check4_desktop: 'If they are different, remove it: someone on this network changed the file. Always check on a network that isn’t yours.',
      failed_desktop: 'Not trusted yet. Check that the certificate was added as a trusted authority and that this computer is on the same network as the PC. Restarting the browser can help.',
      scope_desktop: 'The certificate is valid only for {host}. To undo it, remove it from the same list.',
      doneBody_desktop: 'This computer trusts your PC. Open ii tools and pair.',
    },
    pt: {
      over: 'ii tools · web app',
      title: 'Conectar a {name}',
      lead: 'Faça isto uma vez neste iPhone ou iPad. Assim o Safari confia na conexão com o seu PC.',
      safari: 'Abra esta página no Safari: outros navegadores não conseguem instalar o certificado.',
      closed: 'O PC fechou esta página. Nas Configurações do shell, clique de novo em Conectar um aparelho e leia o novo código.',
      doneTitle: 'Tudo pronto',
      doneBody: 'Este aparelho confia no seu PC. Abra o ii tools e siga os passos para adicioná-lo à Tela de Início.',
      open: 'Abrir o ii tools',
      s1: 'Baixe o certificado',
      s1b: 'O Safari pergunta se pode baixar um perfil de configuração. Toque em Permitir.',
      get: 'Baixar',
      s2: 'Instale o perfil',
      s2b: 'Abra os Ajustes, toque em Perfil Baixado, perto do topo, e depois em Instalar.',
      s2c: 'O iPhone avisa “Não Assinado” ou “Não Verificado”. É o esperado: só uma empresa que a Apple já conhece poderia assinar, e este perfil foi criado pelo seu próprio PC.',
      check: 'Como conferir se é o certo',
      check1: 'Na tela do perfil, toque em Mais Detalhes e depois no certificado, ii tools ({name}).',
      check2: 'Role até o fim e ache SHA-256, em Impressões Digitais. Os quatro primeiros pares e os quatro últimos têm de ser iguais aos do PC: clique em Conferir o certificado por lá.',
      check3: 'Já instalou? Os mesmos detalhes ficam em Ajustes → Geral → VPN e Gerenciamento de Dispositivo.',
      check4: 'Se forem diferentes, não instale: alguém nesta rede trocou o arquivo. Em um Wi-Fi que não é seu, confira sempre.',
      s3: 'Ative a confiança',
      s3b: 'Nos Ajustes, vá em Geral → Sobre → Certificados Confiáveis e ative ii tools ({name}).',
      s4: 'Volte aqui e teste',
      s4b: 'Quando o teste passar, o ii tools abre por aqui.',
      test: 'Testar conexão',
      testing: 'Testando…',
      failed: 'Ainda não é confiável. Veja se o passo 3 está ativado e se este aparelho está no mesmo Wi-Fi do PC. Redes de convidados costumam não funcionar.',
      scope: 'O certificado vale somente para {host}. Para desfazer, remova o perfil em Ajustes → Geral → VPN e Gerenciamento de Dispositivo.',
      lead_android: 'Faça isto uma vez neste aparelho. Assim o Chrome confia na conexão com o seu PC.',
      s1b_android: 'Use o Chrome: o Firefox não usa os certificados instalados no Android.',
      s2_android: 'Instale o certificado',
      s2b_android: 'Abra as Configurações do aparelho e pesquise “certificado CA”. Escolha essa opção, toque em Instalar mesmo assim e selecione o arquivo baixado, ii-tools-{name}.crt.',
      s2c_android: 'O Android avisa que seu tráfego poderia ser visto. É o aviso dele para qualquer certificado adicionado: este só funciona para {host}.',
      check1_android: 'Nas Configurações, pesquise “Ver certificados de segurança”, abra a aba Usuário e toque em ii tools ({name}).',
      check2_android: 'Ache a impressão digital SHA-256. Na tela do PC, clique em Conferir o certificado: os quatro primeiros pares e os quatro últimos têm de ser iguais.',
      check4_android: 'Se forem diferentes, remova: alguém nesta rede trocou o arquivo. Em um Wi-Fi que não é seu, confira sempre.',
      failed_android: 'Ainda não é confiável. Veja se o certificado está instalado e se este aparelho está no mesmo Wi-Fi do PC. Redes de convidados costumam não funcionar.',
      scope_android: 'O certificado vale somente para {host}. Para desfazer, remova-o na aba Usuário dos certificados de segurança, nas Configurações.',
      lead_desktop: 'Faça isto uma vez neste computador. Assim o navegador confia na conexão com o seu PC.',
      s1b_desktop: 'É um arquivo pequeno, ii-tools-{name}.crt.',
      s2_desktop: 'Adicione ao navegador',
      s2b_desktop: 'Chrome ou Edge: Configurações → Privacidade e segurança → Segurança → Gerenciar certificados, e importe como certificado confiável. Firefox: Configurações → Privacidade e Segurança → Ver certificados → Autoridades → Importar, e confie nele para sites.',
      s2c_desktop: 'No Mac, para o Safari: abra o arquivo no Acesso às Chaves e marque Confiar Sempre.',
      check1_desktop: 'Abra o certificado, ii tools ({name}), nessa mesma lista.',
      check2_desktop: 'Ache a impressão digital SHA-256. Na tela do PC, clique em Conferir o certificado: os quatro primeiros pares e os quatro últimos têm de ser iguais.',
      check4_desktop: 'Se forem diferentes, remova: alguém nesta rede trocou o arquivo. Em uma rede que não é sua, confira sempre.',
      failed_desktop: 'Ainda não é confiável. Veja se o certificado foi adicionado como autoridade confiável e se este computador está na mesma rede do PC. Reiniciar o navegador pode ajudar.',
      scope_desktop: 'O certificado vale somente para {host}. Para desfazer, remova-o dessa mesma lista.',
      doneBody_desktop: 'Este computador confia no seu PC. Abra o ii tools e pareie.',
    },
  };

  const byId = (id) => document.getElementById(id);
  const lang = (navigator.language || '').toLowerCase().startsWith('pt') ? 'pt' : 'en';
  // The fingerprint is not shown here on purpose: whoever could swap the certificate on the way
  // could swap this page too. Only the PC's own screen settles it.
  let info = { name: 'PC', host: '', url: '' };
  let testing = false;

  const ua = navigator.userAgent;
  const ios = /iPhone|iPad|iPod/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1);
  const os = ios ? 'ios' : /Android/.test(ua) ? 'android' : 'desktop';

  // A text with a version for this system wins over the iPhone's, which is the plain one.
  const say = (key) => (text[lang][`${key}_${os}`] ?? text[lang][key]).replace('{name}', info.name).replace('{host}', info.host);

  function render() {
    document.documentElement.lang = lang === 'pt' ? 'pt-BR' : 'en';
    document.querySelectorAll('[data-t]').forEach((el) => {
      el.textContent = say(el.dataset.t);
    });
    byId('pc').textContent = say('title');
    byId('open').href = info.url;
    // Only Apple's systems take a profile, and only they ask for trust apart from installing it.
    byId('get').href = ios ? '/ca.mobileconfig' : '/ca.crt';
    byId('trust').hidden = byId('installed').hidden = !ios;
    byId('browser').hidden = !(ios && /CriOS|FxiOS|EdgiOS|OPiOS|OPT\/|DuckDuckGo|GSA\//.test(ua));
    byId('page').hidden = false;
  }

  // An image from the HTTPS address loads only if the name, the network and the trust all work.
  function reach() {
    return new Promise((resolve) => {
      const img = new Image();
      const timer = setTimeout(() => finish(false), 8000);
      const finish = (ok) => {
        clearTimeout(timer);
        img.onload = img.onerror = null;
        resolve(ok);
      };
      img.onload = () => finish(true);
      img.onerror = () => finish(false);
      img.src = `${info.url}icons/icon-512.png?t=${Date.now()}`;
    });
  }

  async function test(asked) {
    if (testing || !info.url) return;
    testing = true;
    if (asked) byId('result').textContent = say('testing');
    const ok = await reach();
    testing = false;
    byId('result').textContent = asked && !ok ? say('failed') : '';
    byId('done').hidden = !ok;
    byId('steps').hidden = ok;
    if (ok && asked) byId('open').focus();
  }

  async function load() {
    try {
      const res = await fetch('/info.json', { cache: 'no-store' });
      if (!res.ok) throw new Error(String(res.status));
      info = await res.json();
    } catch {
      render();
      byId('closed').hidden = false;
      return;
    }
    render();
    void test(false);
  }

  byId('test').addEventListener('click', () => void test(true));
  // Coming back from the iPhone's Settings.
  document.addEventListener('visibilitychange', () => {
    if (!document.hidden) void test(false);
  });
  void load();
})();
