# Folga — contexto para agentes

App de barra de menus (SwiftUI, macOS 14+, Apple silicon) que mede o disco e o espaço usado por
ChatGPT/Codex, Claude, Antigravity, Muse (`com.meta.endo`), Codex com DeepSeek (`~/.codex-deepseek-env`) e ferramentas de dev (pnpm, npm, Yarn, Node, Deno, uv, Bun, Homebrew, Xcode/Swift, Go, Rust, Gradle,
VS Code, Cursor, Docker, Hugging Face, Playwright/Puppeteer, Whisper, rembg), limpa cache e conversas antigas, e tem "Manter acordado".
Atualizações via Sparkle 2.10.1 (appcast.xml no repo, DMG nos Releases).
Uso e instalação: `README.md`. Aprendizados: `docs/bugs-aprendizados.md`.

## Mapa
- `Sources/Folga/Catalog.swift` — onde cada IA/ferramenta guarda dados; regras de cache e conversas (`group: .ai/.dev`). Único lugar a editar para novos caminhos.
- `Shell.swift` — roda CLIs (docker, pnpm) com PATH próprio; `Docker` (df/prune).
- `Updater.swift` — Sparkle (só ativo em build empacotado, que tem `SUFeedURL`).
- `Scanner.swift` — medição (tamanho alocado + última modificação), `DiskInfo`, `FOLGA_HOME`.
- `Purger.swift` — espaço purgável: afina snapshots locais (`tmutil`) e reserva espaço livre até um piso de 6 GB para o macOS purgar. A reserva é pré-alocação além do fim de um arquivo vazio e já apagado: nunca usar `ftruncate`/escrita nela (o APFS grava zeros em blocos alocados e não escritos ao fechar e trava o disco, ver aprendizados de 2026-12-10).
- `Cleaner.swift` — cache é apagado (pastas somente leitura, como o cache de módulos do Go, ganham permissão de escrita antes); conversas vão para o Lixo; `isSafe` bloqueia tudo fora da home; fechar/reabrir apps.
- `Store.swift` esconde itens sem cache nem conversas antigas (`hasWork`); a barra de armazenamento continua com todas as IAs instaladas.
- `Store.swift` — estado (seleção, opções, aba, fases overview → confirm → cleaning → done). `selectedReports` ignora escolhas salvas de linhas escondidas.
- `KeepAwake.swift` — asserções IOKit (display sleep + user activity a cada 20s), contador da barra de menus.
- `ScreenProtector.swift` — "Protetor de monitor": janelas pretas no nível de blindagem em todas as telas + brilho da tela embutida a 0 via DisplayServices (privado, `dlopen`), com o brilho anterior salvo em UserDefaults e restaurado ao abrir. Nunca usar repouso de tela (`pmset displaysleepnow`, `PreventUserIdleSystemSleep`): bloqueia a sessão, e Gui não quer isso. Só mouse, trackpad ou teclado reais encerram o protetor (`fromDevice`: ignora eventos postados por processos do próprio usuário, ou seja, apps, scripts e agentes, e movimentos sem deslocamento); mudança de telas recobre as telas, o fim do Manter acordado não o encerra e teclas em outro app são vistas pelo contador de inatividade de teclado. `--device-filter-test` confere o filtro sem escurecer. `--protector-probe` só lê o brilho. "Protetor ativo" (`autoDim`): `KeepAwake.setProtectorActive` liga o Manter acordado sem limite (`indefinite`) e um timer de 2s mede a inatividade por `CGEventSource` (o aviso de atividade do Manter acordado não a zera); não escurece se outro processo segura a tela. Barra de menus: lua + tempo até escurecer (`ScreenProtector.dimIn`, publicado só quando muda) + espaço livre nesse modo; clique direito abre o menu rápido. Tempo em segundos (`autoSeconds`, 15 s a 30 min; migra o antigo `autoDimMinutes`). `--active-test` testa com 30 min, sem escurecer.
- `Design.swift` — linguagem visual: Liquid Glass (macOS 26+, `glassControl`, `prominentButton`, `glassGroup`) só em controles e navegação, com recuo para materiais antes do 26; conteúdo em `platter`. `glassEnabled = false` no `--snapshot` (vidro não desenha fora de uma janela viva: os PNGs mostram o recuo).
- `Views.swift` — abas Espaço/Acordado (`Store.tab`, ⌘1/⌘2), aba Espaço, confirmação única e telas de progresso. `AwakeView.swift` — aba Acordado (anel, durações, cartão do protetor). `MenuController.swift` — item de status + janela própria (NSPanel) com topo preso sob a barra; `--panel-probe` mede o vão. `Debug.swift` — flags de linha de comando.
- `README.md` bilíngue (EN para SEO + PT), `CONTRIBUTING.md`, licença MIT.

## Regras
- Build só com Command Line Tools: não usar macros do SwiftUI (`@State`, `@Observable`, `#Preview`). Estado local via `Flag` + `@StateObject`.
- Nunca rodar limpeza real nos dados do usuário para testar: use `FOLGA_HOME=<pasta falsa> .build/release/Folga --clean-test`.
- Limpeza exige seleção explícita e dupla confirmação; Enter nunca dispara a limpeza.
- Cache de app aberto não é tocado, salvo com "Fechar e reabrir".
- UI em português (pt-BR), minimalista.
- Nunca versionar `.keys/`, `.p12` ou a chave EdDSA privada. Publicar só com `scripts/release.sh` (incrementa appcast; `BUILD_NUMBER` sempre sobe).
- Nunca rodar "Liberar purgável" no disco real para testar: tira arquivos do iCloud do Mac. Use `--purge-test` com `FOLGA_HOME` em outro disco, em escala (`FOLGA_PURGE_FORCE=1 FOLGA_PURGE_LIMIT_GB=0` vai até o piso) e matando o processo no meio.
- Modelos HF: arquivos são symlinks para `hub/blobs`; só apagar blobs referenciados por um único modelo.

## Verificar
```bash
swift build -c release
.build/release/Folga --report               # números por IA
.build/release/Folga --snapshot /tmp/folga  # PNG de todas as telas (claro/escuro)
.build/release/Folga --awake-test           # + pmset -g assertions
./scripts/build.sh && ./scripts/make-dmg.sh  # dist/Folga.app e dist/Folga-<versão>.dmg
.sparkle/bin/sign_update --verify <dmg> <assinatura> --account marketing.gui.folga
```
