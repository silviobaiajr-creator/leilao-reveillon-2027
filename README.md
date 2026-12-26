# Leilão às Cegas — Réveillon 2027 🥂

Aplicação web multiplayer em tempo real (arquivo único `index.html`) para jogar em família: a TV/notebook comanda o pregão e cada convidado dá seus lances pelo celular, usando **Supabase Realtime** + **Postgres RPCs atômicas**.

## Link ao vivo
- **App (GitHub Pages):** https://silviobaiajr-creator.github.io/leilao-reveillon-2027/

## Como jogar
1. **Na TV / Notebook (Leiloeiro):**
   - Clique em **Criar Nova Sala** (opcionalmente defina um PIN de 4 dígitos — se deixar em branco, um PIN é gerado automaticamente).
   - Clique em **SALA: XXXX** no topo para exibir o **QR Code** e copiar o link para o WhatsApp da família.
   - Guarde o **PIN** (mostrado só na tela do leiloeiro e no modal do QR) para retomar a sala depois, se precisar.
2. **Nos celulares (Participantes):**
   - Escaneie o QR Code ou acesse o link com `?sala=XXXX`.
   - Escolha seu nome e avatar e clique em **Entrar no Leilão**.
   - Se a tela bloquear ou recarregar, você volta direto para a sala mantendo saldo e vitórias.
3. **Sem celular (Modo híbrido):**
   - Use **+ Placa Manual** no topo da TV para cadastrar crianças, idosos ou duplas e lance clicando no card deles (com suporte a **Consórcio** para dividir o valor entre dois jogadores).

## Segurança e isolamento
- Utiliza tabelas próprias com prefixo `leilao_` (`leilao_rooms` e `leilao_room_secrets`) no Supabase, sem tocar nas demais tabelas do projeto.
- Os itens secretos (`secretItem` e `type`) ficam em `leilao_room_secrets`, com RLS ativado e sem acesso direto via API pública. Os convidados só veem o conteúdo de um lote depois que o leiloeiro clicar em **Revelar**.
- Ações administrativas (revelar, vender, desfazer, editar lotes/jogadores, resetar, lançar consórcio ou placa manual) exigem o **PIN do leiloeiro** validado no banco via `SECURITY DEFINER`.

## Limpeza após a festa (opcional)
Para apagar as salas criadas no banco depois do Réveillon:
```sql
DELETE FROM public.leilao_rooms;
```
(A tabela `leilao_room_secrets` é removida em cascata automaticamente.)
