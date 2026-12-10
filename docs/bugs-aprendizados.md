# Bugs e aprendizados

## 2026-10-15 — `@State` não compila só com Command Line Tools
- **Problema:** `swift build` falha com `external macro implementation type 'SwiftUIMacros.StateMacro' could not be found`.
- **Causa:** no SDK atual `@State` é uma macro; o plugin `SwiftUIMacros` vem com o Xcode, não com as Command Line Tools.
- **Solução:** estado local via `@StateObject` com um `ObservableObject` mínimo (`Flag` em `Views.swift`).
- **Prevenção:** sem Xcode instalado, evitar `@State`, `@Observable`, `#Preview` e outras macros do SwiftUI.

## 2026-11-16 — Certificado autoassinado assina sem precisar de confiança
- **Contexto:** sem conta Apple Developer, mas com o Sparkle exigindo a mesma identidade entre versões.
- **Achado:** um certificado autoassinado com EKU `codeSigning`, importado com `-T /usr/bin/codesign`, assina sem prompt mesmo aparecendo como `CSSMERR_TP_NOT_TRUSTED`. O requisito designado vira `certificate root = H"<sha1>"`, estável entre builds.
- **Prevenção:** não é preciso marcar o certificado como confiável (`add-trusted-cert`). Sem o certificado no Keychain, o build sai ad-hoc e não serve como atualização.

## 2026-11-16 — Cache do Hugging Face com blobs compartilhados
- **Problema:** as pastas `models--*` mediam KB, mas o hub tinha 2,7 GB.
- **Causa:** no layout novo, os arquivos de cada modelo são symlinks para `hub/blobs/<xx>/<hash>`, que é compartilhado.
- **Solução:** seguir os symlinks e atribuir a cada modelo só os blobs que nenhum outro modelo referencia; apagar a pasta do modelo junto com esses blobs.

## 2026-11-16 — Vão entre a barra de menus e a janela do Folga
- **Problema:** depois de recolher "Desenvolvimento", a janela abria com um vão do tamanho da lista abaixo da barra de menus.
- **Causa provável:** o AppKit redimensiona janelas a partir da borda de baixo; quando o conteúdo da `MenuBarExtra(.window)` encolhe, o topo desce. Não reproduz numa `NSWindow` comum com `NSHostingController`, e clique sintético no item de status não abre a janela, então não deu para medir automaticamente.
- **Solução:** `TopAnchor` observa `didResize`/`didBecomeKey` da janela e reancora o topo sob a barra de menus.

## 2026-11-16 — Binário de `swift build` sem achar o Sparkle
- **Problema:** `.build/release/Folga --report` falhava com `Library not loaded: @rpath/Sparkle.framework`.
- **Causa:** o rpath só tinha `@executable_path/../Frameworks` (layout do `.app`); no `swift build` o framework fica ao lado do binário.
- **Solução:** adicionar também `-rpath @executable_path` no `Package.swift`.

## 2026-11-16 — codesign recusa assinar dentro do iCloud Drive
- **Problema:** `resource fork, Finder information, or similar detritus not allowed` ao assinar `dist/Folga.app`.
- **Causa:** o iCloud Drive grava atributos estendidos nos arquivos e volta a gravar mesmo depois de um `xattr -cr`.
- **Solução:** `build.sh` monta e assina o `.app` numa pasta temporária fora do iCloud e só então copia (`ditto`) para `dist/`.

## 2026-11-16 — MenuBarExtra não respeita âncora no topo
- **Problema:** mesmo com `TopAnchor`, expandir e recolher "Desenvolvimento" deixava um vão sob a barra de menus (v1.2).
- **Causa:** a janela da `MenuBarExtra(.window)` é posicionada pelo próprio SwiftUI, que sobrescreve ajustes de frame feitos de fora.
- **Solução:** `MenuController` com `NSStatusItem` + `NSPanel` próprios; `SizingHostingView` avisa quando o conteúdo muda de altura e o painel é redimensionado com o topo preso 4 pt abaixo do item. `--panel-probe` abre a janela real e mede o vão.

## 2026-12-09 — "Espaço purgável" do CleanMyMac não é cache de IA
- **Contexto:** o CleanMyMac mostrava "Liberar Espaço Purgável: até 44,8 GB" e o Folga parecia não enxergar esse espaço.
- **Achado:** purgável = `volumeAvailableCapacityForImportantUsage` − `volumeAvailableCapacity`. Neste Mac era ~45 GB, sem snapshots locais, com "Otimizar armazenamento" do iCloud ligado e ~64 GB em `~/Documents`: a maior parte são arquivos do iCloud que o macOS pode tirar do disco. O "disponível" do Folga (e do Finder) já incluía esse espaço.
- **Solução:** mostrar purgável e livre de fato separados; liberar sob demanda por pressão de disco (arquivo pré-alocado até 2 GB livres) com aviso de riscos e confirmação. Testar só com `FOLGA_HOME` em outro volume.
- **Prevenção:** não tratar purgável como cache recuperável por app; liberar força o iCloud a despejar arquivos locais.

## 2026-12-09 — Caches de IA fora do catálogo
- **Achado:** o Chrome do agente do Antigravity (`~/.gemini/antigravity-browser-profile`) guarda o modelo Gemini Nano (`OptGuideOnDeviceModel`, ~4 GB) e caches Chromium; o Claude usa `Cache.noindex`/`Code Cache.noindex` e `Partitions/*/`; versões antigas de extensões ficam em `~/.antigravity*/extensions`.
- **Solução:** regras `contentsInEach` (partições) e `olderExtensions` (ID = nome até o "-" seguido de dígito).
- **Fora de escopo:** `vm_bundles` do Claude (~12 GB, imagem da VM com dados de sessão), `~/.codex/thread_history_*.sqlite` (histórico) e imagens geradas não são cache.

## 2026-12-10 — "Liberar purgável" da 1.5 travou o Mac e o desligamento
- **Problema:** depois de liberar o purgável, o Folga não fechava; ao desligar, o Mac ficou em tela preta até forçar no botão físico.
- **Causa confirmada:** o arquivo de pressão era pré-alocado (`F_PREALLOCATE`) e depois estendido com `ftruncate` por cima dos blocos, e só então fechado e apagado. Blocos alocados e nunca escritos dentro do tamanho do arquivo obrigam o APFS a gravar zeros ao liberar o vnode (`apfs_vnop_inactive` → `apfs_flush_allocated_unwritten_ranges`), no kernel e segurando uma trava do sistema de arquivos. Com dezenas de GB e o disco quase cheio, o processo ficou impossível de encerrar e o `sync` do desligamento esperou por ele (relatório `shutdown_stall`). Reproduzido no SSD: 5 GB nessa ordem levam 1,8 s para fechar; sem `ftruncate`, 0 s.
- **Solução:** reservar além do fim de um arquivo vazio, apagado logo depois de aberto (`unlink` antes de reservar), sem nunca estender nem escrever. Fechar ou matar o processo solta tudo na hora. Piso subiu para 6 GB; pedaços menores perto do piso. Testado no SSD: 100 GB em 1,4 s; 474 GB até o piso em 24,6 s; `kill -9` no meio devolve o espaço em 1 s, sem sobras.
- **Prevenção:** testar operações de disco no tamanho real (dezenas de GB) e com o processo morto no meio; nunca combinar pré-alocação com aumento do tamanho do arquivo.

## 2026-12-10 — Cache de módulos do Go é somente leitura
- **Problema:** `FileManager.removeItem` falha em `~/go/pkg/mod`: o Go grava os módulos com pastas sem permissão de escrita, de propósito.
- **Solução:** se a remoção falhar, dar `u+rwx` às pastas (sem seguir symlinks, só dentro da home) e tentar de novo. Testado numa home falsa no SSD.
- **Prevenção:** ao incluir caches de outras ferramentas, testar a limpeza com as permissões reais delas.
