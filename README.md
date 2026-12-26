# Leilão às Cegas — Réveillon 2027 🥂

Aplicação web multiplayer em tempo real (arquivo único `index.html`) com **3 telas dedicadas**, usando **Supabase Realtime** + **Postgres RPCs atômicas**.

## Link ao vivo
- **App (GitHub Pages):** https://silviobaiajr-creator.github.io/leilao-reveillon-2027/

## As 3 telas do sistema
1. **🎙️ Leiloeiro (Controle — protegido por PIN):**
   - Use no **seu celular ou notebook** para conduzir o pregão sem expor spoilers na TV.
   - Mostra todos os participantes, saldos, placas manuais, consórcio, **cola secreta do prêmio atual (só você vê)**, últimos lances, cronômetro, configurações e impressão A4.
   - Som **desligado por padrão** (para não dar eco com a TV), podendo ligar quando quiser.
   - No botão **SALA: XXXX** você copia tanto o link dos **participantes** (`?sala=XXXX`) quanto o link da **TV** (`?tv=XXXX`) ou abre a TV direto em nova aba.
2. **📺 Tela da TV / Telão (somente leitura — sem PIN):**
   - Abra na **TV ou computador ligado na TV** digitando apenas o código da sala (ou abrindo `?tv=XXXX`).
   - Zero botões de configuração — exibe em letras grandes a caixa misteriosa, a **dica do prêmio**, o **cronômetro**, o **maior lance / vencedor**, a **movimentação dos últimos lances** e a revelação com confetes.
   - Som **ligado por padrão** (basta um clique/toque na tela para o navegador liberar o áudio).
   - O botão **QR** na TV exibe apenas o QR Code dos convidados e o código da sala — **nunca mostra o PIN**.
3. **📱 Participante (Celular):**
   - Escaneie o QR Code ou acesse o link com `?sala=XXXX`.
   - Escolha seu nome e avatar e clique em **Entrar no Leilão**.
   - Se a tela bloquear ou recarregar, você volta direto para a sala mantendo saldo e vitórias.

## Segurança e isolamento
- Utiliza um projeto **Supabase dedicado e exclusivo** (`Leilao-Reveillon-2027`), 100% independente do AutoGestorWeb.
- Os itens secretos (`secretItem` e `type`) ficam em `leilao_room_secrets`, com RLS ativado e sem acesso direto via API pública. Os convidados e a TV só veem o conteúdo de um lote depois que o leiloeiro clicar em **Revelar na TV**.
- Ações administrativas (revelar, vender, desfazer, editar lotes/jogadores, resetar, lançar consórcio ou placa manual) exigem o **PIN do leiloeiro** validado no banco via `SECURITY DEFINER`.

## Limpeza após a festa (opcional)
Para apagar as salas criadas no banco depois do Réveillon:
```sql
DELETE FROM public.leilao_rooms;
```
(A tabela `leilao_room_secrets` é removida em cascata automaticamente.)
