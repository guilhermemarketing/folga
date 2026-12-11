# Folga — free up disk space used by AI apps and developer caches on macOS

**Folga** is a free, open-source macOS menu bar app that shows how much disk space AI apps
(ChatGPT/Codex, Claude, Antigravity, Muse, Codex with DeepSeek) and developer tools (npm, pnpm, uv, Docker, Hugging Face models,
Playwright…) are using, and safely cleans their caches with two confirmations. It also keeps your
Mac awake with a menu bar countdown.

Native SwiftUI · Apple silicon · macOS 14+ · auto-updates via Sparkle · MIT license

[English](#english) · [Português](#português)

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/folga-dark.png">
    <img src="docs/images/folga-light.png" width="360" alt="Folga menu bar window: free disk space, AI apps and developer caches, keep awake timer">
  </picture>
</p>

---

## English

### Why Folga

AI desktop apps and dev toolchains quietly eat tens of gigabytes: Electron caches, old Claude Code
versions, Codex session logs, npm and pnpm stores, uv wheels, Hugging Face and Whisper models,
outdated Playwright browsers, Docker images. Folga puts all of that in one small menu bar window,
tells you what is safe to remove, and removes only what you pick.

### Features

- **Disk meter in the menu bar**: free space at a glance, with a storage bar per AI app.
- **Purgeable space**: shows how much of the "available" space macOS is still holding (iCloud files
  kept on this Mac, local Time Machine snapshots, system caches) and can free it on demand, after a
  risk warning (see below).
- **AI apps**: ChatGPT / Codex, Claude (desktop + Claude Code), Antigravity, Muse (Meta) and Codex run
  against DeepSeek from its own home (`~/.codex-deepseek-env`). Apps that are not on your Mac, or have nothing to clean, are hidden. Shows app size, cache,
  chat history and what you could free right now, including cache locked by an open app.
- **Developer caches**: pnpm, npm (+ npx), Yarn, Node (node-gyp, Corepack, nvm, Prisma engines), Deno,
  Python (uv + pip), Bun, Homebrew downloads, Xcode (DerivedData, simulator caches, SwiftPM, CocoaPods),
  Go, Rust (Cargo), Gradle, VS Code and Cursor (caches and old extension versions), Docker (`system prune`,
  never volumes), Hugging Face models, Playwright + Puppeteer browsers, Whisper models, rembg
  background-removal models. Tools with nothing to clean are hidden.
- **Safe by design**: nothing is selected by default, double confirmation before anything is removed,
  Enter never triggers a cleanup, caches of running apps are left alone (or Folga closes and reopens
  the app, if you ask), old chats go to the Trash, and nothing outside your home folder is ever touched.
- **Two sides, one glance**: **Space** (disk, what each app can free, one Clean button) and **Awake**
  (a ring you tap to turn on, durations from 30 min to no limit, and the monitor protector). ⌘1 and ⌘2
  switch sides; the window remembers the last one. Liquid Glass on macOS 26, materials before it.
- **Keep awake**: prevents display sleep, screen saver and idle lock for 30 min, 1, 2, 4 or 8 h, or with
  no limit, with a countdown ring and a compact countdown in the menu bar (`2h15`, `29m`, `∞`).
- **Monitor protector**: blacks out every screen and turns the built-in display to minimum brightness,
  without sleeping or locking the session. The Mac keeps working (agents, downloads, cloud sessions) until
  you touch the mouse, trackpad or keyboard; then everything is back as it was. Nothing else ends it: not
  events posted by apps or agents, not a display coming or going, not a timer. **Active protector**
  keeps the Mac awake with no time limit and darkens by itself after 15 s to 30 min idle (not while another
  app keeps the display on, such as a video or a call). The menu bar shows a moon, the time left before it darkens and the free space (`4m · 116 GB`); right-click the icon
  to turn it on or off.
- **Auto-updates** through [Sparkle](https://sparkle-project.org), with EdDSA-signed releases.

### Install

1. Download the latest `.dmg` from [Releases](https://github.com/guilhermemarketing/folga/releases).
2. Drag **Folga** to Applications and open it.
3. Folga isn't notarized by Apple, so the first time go to **System Settings → Privacy & Security →
   Open Anyway** (or run `xattr -dr com.apple.quarantine /Applications/Folga.app`).

Updates arrive automatically after that. The UI is in Brazilian Portuguese for now; translations are welcome.

### What gets cleaned

| Item | Removed | How |
|---|---|---|
| ChatGPT, Claude, Antigravity: cache | Chromium/Electron caches (including Claude's `Partitions/*`), `~/Library/Caches/<app>`, logs, old Claude Code versions, pending updates; Antigravity's agent browser caches and its on-device Gemini Nano model (`OptGuideOnDeviceModel`, re-downloaded when needed); old editor extension versions | Deleted (apps rebuild them) |
| Muse | `~/Library/Caches/com.meta.endo` | Deleted |
| DeepSeek (Codex) | Codex cache and logs, npm and Playwright caches inside `~/.codex-deepseek-env`; sessions unused for N days go to the Trash (the Codex runtime stays) | Deleted / Trash |
| ChatGPT, Claude, Antigravity: chats | Codex, Claude Code (except `memory/`) and Antigravity sessions and browser recordings unused for N days (7/30/90) | Moved to Trash |
| pnpm | Metadata cache and old store versions, then `pnpm store prune` | Deleted |
| npm | `_cacache`, logs, npx packages unused for 7+ days | Deleted |
| Node | node-gyp headers, Corepack and nvm caches | Deleted |
| Python (uv) | uv and pip caches (environments and installed Pythons stay) | Deleted |
| Bun | Package cache | Deleted |
| Docker | `docker system prune -a` + `builder prune` (volumes never), needs Docker running | Removed by Docker |
| Hugging Face | Downloaded models and datasets (except Whisper); blobs shared between models stay | Deleted |
| Playwright + Puppeteer | Old browser builds; the newest of each stays | Deleted |
| Whisper | Whisper models from Hugging Face and openai-whisper | Deleted |
| rembg | `~/.u2net` and `~/.rembg/models` | Deleted (downloaded again when used) |

### Purgeable space

macOS counts purgeable space as available, and frees it by itself when the disk fills up. **Free up…**
does it now, like other cleaners: it thins local Time Machine snapshots, then fills the disk with a
temporary reservation (never below 6 GB free) so macOS purges, and drops it. It deletes nothing of
yours directly, but it has side effects you confirm first: iCloud Drive files may leave the Mac (they
download again when opened), local snapshots go away, the disk is nearly full for a few minutes, and
system caches come back with use. Only worth it right before you need real free space.

Every path lives in [`Sources/Folga/Catalog.swift`](Sources/Folga/Catalog.swift).

### Contributing

Folga is open source and contributions are very welcome: new apps and tools to measure (Cursor,
Windsurf, Ollama, LM Studio, Xcode DerivedData…), translations, bug fixes and UI polish.
See [CONTRIBUTING.md](CONTRIBUTING.md). Adding a new cache is usually a few lines in `Catalog.swift`.

Build from source with just the Command Line Tools (`xcode-select --install`):

```bash
git clone https://github.com/guilhermemarketing/folga.git && cd folga
swift build -c release
.build/release/Folga --report   # what Folga sees on your Mac, as text
./scripts/build.sh              # dist/Folga.app
```

### License

[MIT](LICENSE). Not affiliated with OpenAI, Anthropic, Google or any tool vendor; names and icons belong to their owners.

---

## Português

Medidor de disco na barra de menus do macOS (Apple silicon, macOS 14+) para o que as IAs e as
ferramentas de desenvolvimento ocupam. Mostra o espaço livre e quanto cada uma pesa, e libera espaço
com seleção explícita e dupla confirmação. Também tem um "Manter acordado" com cronômetro.

- **IAs:** ChatGPT/Codex, Claude, Antigravity, Muse (Meta) e o Codex com DeepSeek (`~/.codex-deepseek-env`);
  as que não estão no Mac ou não têm nada para limpar não aparecem
- **Desenvolvimento:** pnpm, npm, Yarn, Node (com engines do Prisma), Deno, Python (uv + pip), Bun,
  Homebrew, Xcode e Swift (DerivedData, simuladores, SwiftPM, CocoaPods), Go, Rust (Cargo), Gradle,
  VS Code e Cursor (cache e versões antigas de extensões), Docker, modelos Hugging Face,
  Playwright + Puppeteer, Whisper e rembg (remoção de fundo); só aparece o que tem algo para limpar
- **Espaço purgável:** mostra quanto do "disponível" o macOS ainda guarda (arquivos do iCloud neste Mac,
  instantâneos locais do Time Machine, caches do sistema) e libera sob demanda, depois de um aviso de riscos

### Instalar

Baixe o `.dmg` mais recente em [Releases](https://github.com/guilhermemarketing/folga/releases),
arraste o Folga para Aplicativos e abra. O app não tem assinatura paga da Apple, então, na primeira vez,
vá em **Ajustes do Sistema → Privacidade e Segurança → Abrir Mesmo Assim** (ou rode
`xattr -dr com.apple.quarantine /Applications/Folga.app`).

Depois disso, as atualizações chegam sozinhas pelo Sparkle (checagem diária; ⚙︎ → **Procurar
atualizações…** força agora). Em ⚙︎ também dá para ligar **Abrir ao iniciar sessão** e escolher o que
conta como conversa antiga (7, 30 ou 90 dias).

### O que ele limpa

Na aba **Espaço**, cada linha mostra quanto dá para liberar agora. Toque nos itens (o círculo vira ✓; o
círculo do título de cada seção escolhe todos), toque em **Limpar …** e, na tela de confirmação, ajuste
cache, conversas paradas (7, 30 ou 90 dias) e "Fechar e reabrir" antes de **Limpar agora**. Enter nunca
dispara a limpeza. Em laranja, o cache que um app aberto segura ("+3 GB se fechar o app").
A tabela acima (em inglês) lista cada item. O cache de um app aberto não é tocado (o Folga pode
fechar, limpar e reabrir, se você pedir). Configurações, login, cookies, memórias e imagens geradas
nunca são tocados.

### Espaço purgável

O macOS conta o purgável como disponível e o libera sozinho quando o disco enche. **Liberar…** faz isso
agora: afina os instantâneos locais do Time Machine, reserva o espaço livre temporariamente (sem nunca
deixar menos de 6 GB livres) para o macOS purgar e solta a reserva. Nada seu é apagado diretamente, mas
há efeitos colaterais, que você confirma antes: arquivos do iCloud Drive podem sair do Mac (voltam a ser
baixados ao abrir), os instantâneos locais somem, o disco fica quase cheio por alguns minutos e os caches
do sistema voltam com o uso. Só vale antes de precisar de espaço livre de fato.

### Manter acordado

Na aba **Acordado**, toque no anel para ligar ou desligar, ou escolha 30 min, 1, 2, 4, 8 h ou ∞ (sem
limite): escolher liga na hora, contando de agora. Enquanto ligado, a tela não apaga, a proteção de tela
não entra e a sessão não bloqueia por inatividade (⌃⌘Q continua funcionando). A barra de menus e a aba
mostram o tempo restante.

**Protetor de monitor** escurece todas as telas e baixa o brilho da tela embutida ao mínimo, sem pôr a
tela para dormir e sem bloquear a sessão. O Mac continua trabalhando (agentes, downloads, tarefas na nuvem)
até você usar o mouse, o trackpad ou o teclado: aí tudo volta como estava, com o brilho de antes. Nada mais
interrompe: nem eventos simulados por apps ou agentes, nem um monitor ligado ou desligado, nem o fim do
"Manter acordado". Se o brilho automático subir a tela embutida, o Folga a baixa de novo.

**Escurecer sozinho após** (o "Protetor ativo") liga o "Manter acordado" sem limite de tempo e escurece a
tela sozinho depois de 15 s a 30 min sem mouse nem teclado (escolher um tempo já liga), até você desligar. Se o Mac já estava acordado
sem limite, desligar o Protetor ativo mantém o Mac acordado. Não escurece enquanto outro app mantém a tela ligada
(vídeo, apresentação, chamada). Enquanto ligado, a barra de menus mostra uma lua, o tempo até escurecer e o espaço livre (`4m · 116 GB`). Clique com o botão direito
no ícone da barra de menus para ligar ou desligar o Protetor ativo ou escurecer na hora.

### Desenvolvimento

Só precisa das Command Line Tools (`xcode-select --install`).

```bash
swift build -c release
.build/release/Folga --report                 # o que o app enxerga, em texto
.build/release/Folga --snapshot /tmp/folga    # renderiza as telas em PNG (claro e escuro)
.build/release/Folga --awake-test             # liga por 6s; confira com: pmset -g assertions
FOLGA_HOME=/tmp/casa-falsa .build/release/Folga --clean-test   # limpeza só numa home falsa
FOLGA_HOME=<pasta em outro disco> FOLGA_PURGE_FORCE=1 FOLGA_PURGE_LIMIT_GB=0 .build/release/Folga --purge-test  # reserva até o piso
FOLGA_SCRATCH=<pasta> ./scripts/build.sh      # build fora de .build (ex.: SSD externo)
./scripts/build.sh                            # dist/Folga.app
./scripts/make-dmg.sh                         # dist/Folga-<versão>.dmg
```

### Publicar uma versão (mantenedor)

1. Aumente `MARKETING_VERSION` e `BUILD_NUMBER` em `version.env`.
2. `./scripts/release.sh "O que mudou"`: gera e assina o DMG, cria o release no GitHub,
   adiciona a versão ao `appcast.xml` e faz push.

Isso precisa, no Mac que publica, da chave EdDSA do Sparkle no Keychain (conta `marketing.gui.folga`;
para importar: `.sparkle/bin/generate_keys --account marketing.gui.folga -f backup.txt`) e do
certificado "Folga Local Signing" (importe o `.p12`). Sem o certificado, o build sai ad-hoc e não
serve como atualização.
