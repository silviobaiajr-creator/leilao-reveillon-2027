# Leilão da Família Baia — Réveillon 2027 🥂

Aplicação web multiplayer em tempo real com **3 URLs independentes** (uma para cada papel), usando **Supabase Realtime** + **Postgres RPCs atômicas** e moeda oficial **Baias (`B$`)**.

## Os 3 links ao vivo (GitHub Pages)
1. **🎙️ Leiloeiro (tela principal — só para você):**
   https://silviobaiajr-creator.github.io/leilao-reveillon-2027/
   - Abre direto a tela limpa para **configurar e criar a sala** (saldo inicial livre de `B$ 1` a `B$ 1.000.000`, tempo padrão de `5s` a `600s`, PIN opcional e edição prévia dos lotes).
   - No rodapé tem um link discreto para retomar uma sala já criada (código + PIN).
   - Dentro da sala: botão **📲 WhatsApp** (1 clique), **QR Code**, link da TV, cola secreta do prêmio, placas manuais, consórcio, cronômetro, configurações, **🏆 Relatório** (parcial e final com emojis pronto para o WhatsApp da família) e impressão A4.
2. **📺 Telão da TV (somente leitura — sem PIN e sem configurações):**
   https://silviobaiajr-creator.github.io/leilao-reveillon-2027/tv.html
   - Aceita `?sala=XXXX` para entrar direto (ex.: `tv.html?sala=4829`).
   - Exibe caixa misteriosa / revelação com confetes, dica do prêmio, cronômetro gigante, maior lance / vencedor, movimentação dos últimos 5 lances e QR Code público (nunca mostra o PIN).
   - **Som ligado por padrão** (no controle do leiloeiro fica mudo por padrão para não dar eco).
3. **📱 Participante (celular — link do QR Code e WhatsApp):**
   https://silviobaiajr-creator.github.io/leilao-reveillon-2027/entrar.html
   - Aceita `?sala=XXXX` (já vem preenchido no QR Code e no botão do WhatsApp).
   - **Dica compacta** no topo e **8 botões grandes de lance rápido** (`+ B$ 1`, `+ B$ 2`, `+ B$ 3`, `+ B$ 4`, `+ B$ 5`, `+ B$ 10`, `+ B$ 15`, `+ B$ 20`) ocupando a maior parte da tela, além de valor livre e `ALL-IN`.

## Sala de espera e contagem regressiva antes de cada lote
- Toda nova sala, reset ou **passagem para um próximo lote ainda não vendido** entra em **Sala de Espera** (`AGUARDANDO PERMISSÃO`): os lances ficam travados até o leiloeiro autorizar a abertura do lote.
- O leiloeiro pode configurar a **contagem regressiva antes de cada lote** (`0s` a `600s`) na criação da sala, no card de início do lote ou em **⚙️ Config**, e clicar em **🚀 INICIAR LOTE** (ou **⚡ Liberar Agora**).
- Durante a contagem, a TV e todos os celulares exibem o cronômetro regressivo ao vivo; ao chegar em **`00:00`**, os lances são destravados automaticamente no banco e em todas as telas.
- Na **TV**, a dica do prêmio e a lista de participantes se autoajustam automaticamente à maior fonte possível de acordo com o tamanho da tela e do texto.

## Dinâmica do cronômetro (Opção 2)
- Enquanto o tempo está parado (`00:30` sem iniciar), os lances estão liberados normalmente (ideal enquanto você lê a dica).
- Ao iniciar o tempo (qualquer duração de **`5s` a `600s`** configurável na criação da sala, clicando no relógio da barra superior ou em **⚙️ Config**), todo lance nos últimos **5 segundos** renova o relógio para **`00:05`** (anti-sniping).
- Quando o relógio chega em **`00:00`**, os lances são **travados automaticamente no banco e nos celulares** (`TEMPO_ESGOTADO`), aguardando o leiloeiro clicar em **🔨 VENDIDO!** (ou reiniciar o tempo em `↺`).

## Limpeza e reset total
- Na tela inicial do Leiloeiro, clique em **🧹 Limpar salas antigas (zerar tudo)** para ver todas as salas existentes e apagar tudo (digitando `ZERAR`) ou limpar o cache local do navegador.
- Dentro de uma sala, em **⚙️ Config → 🔧 Saldo & Reset**, você também pode usar **Resetar Leilão** (reinicia só a sala atual), **Limpar outras salas antigas** ou **Encerrar e Apagar Esta Sala**.

## Segurança, 1 participante por aparelho e isolamento
- **1 participante por aparelho + Porteiro da Sala:** o aparelho fica vinculado à conta (via `localStorage`, Cookie e `IndexedDB`). Por padrão, toda nova sala já inicia com o **Porteiro ativo** (`🔒 Trancado`), exigindo aprovação em 1 clique (**✅ Aprovar / ❌ Recusar**) desde o primeiro participante *(você pode desmarcar na criação ou alternar em **🔓 Aberto / 🔒 Trancado** na barra superior a qualquer hora)*. Quem já foi aprovado reconecta normalmente pelo próprio nome mantendo saldo real e bloqueios.
- **Bloquear / Desbloquear participante:** em **⚙️ Config → Participantes**, o leiloeiro pode travar e destravar lances/consórcios de qualquer participante a qualquer momento.
- Projeto **Supabase dedicado e exclusivo** (`Leilao-Familia-Baia`), 100% independente do AutoGestorWeb.
- Itens secretos ficam em `leilao_room_secrets` (RLS ativado, sem acesso via API pública). Ações administrativas exigem o **PIN do leiloeiro**.
