# AGENTS.md — Leilão da Família Baia (Réveillon 2027)

Guia rápido para assistentes que trabalharem neste repositório em conversas futuras.

## Visão Geral do Projeto
- **Nome:** Leilão da Família Baia — Réveillon 2027
- **Moeda:** Baias (`B$`) — nunca usar `R$` na interface, textos ou notas imprimíveis.
- **Hospedagem:** GitHub Pages (`main` → `https://silviobaiajr-creator.github.io/leilao-reveillon-2027/`)
- **As 3 telas independentes (e links encurtados):**
  - **Leiloeiro (Host):** `index.html` → https://is.gd/baiahost
  - **Telão da TV (somente leitura):** `tv.html` → https://is.gd/baiatv
  - **Participante (celular):** `entrar.html` → https://is.gd/baia27

## Backend Supabase Dedicado (100% Isolado)
- **Projeto:** `Leilao-Familia-Baia`
- **Project Ref:** `lkojrehlklcwfycrhgzq`
- **URL:** `https://lkojrehlklcwfycrhgzq.supabase.co`
- **Schema consolidado:** [supabase/SETUP_COMPLETO.sql](./supabase/SETUP_COMPLETO.sql)
- **Regra rígida de isolamento:** **NUNCA** toque no projeto `AutoGestorWeb-Oficial` ou em qualquer recurso da organização `AutoGestor-Nova`.

## Como Executar SQL Administrativo / Gerenciar o Banco
- O plugin OAuth `supabase_mcp` pode estar conectado a outra organização (`AutoGestor-Nova`) e não ter permissão em `lkojrehlklcwfycrhgzq`.
- Para operar no banco `lkojrehlklcwfycrhgzq`, carregue `SUPABASE_ACCESS_TOKEN` do arquivo **local e gitignorado** `.env.local` na raiz deste repositório e chame a **Supabase Management API**:
  - Endpoint SQL: `POST https://api.supabase.com/v1/projects/lkojrehlklcwfycrhgzq/database/query`
  - Header: `Authorization: Bearer $token` e `Content-Type: application/json; charset=utf-8`
  - **Dica PowerShell 5.1:** ao enviar JSON, faça cast explícito `@{ query = [string]$sql } | ConvertTo-Json -Compress` e envie bytes UTF-8 (`[System.Text.Encoding]::UTF8.GetBytes($payload)`).
- **Segurança obrigatória:** **NUNCA** exiba, grave em outros arquivos, logue em commits ou faça push de `.env.local`, `sbp_...` ou `sb_secret_...`.

## Regra Crítica de Compatibilidade Smart TV (`tv.html`)
- `tv.html` é **100% autocontido em ES5 estrito** (sem importar `shared.js` nem `@supabase/supabase-js`).
- **Não** use em `tv.html`: `let`, `const`, `=>`, template literals (`` ` ``), `?.`, `??`, `async`/`await`, `catch {}`, `URLSearchParams`, `.includes(`, `Object.entries`.
- Mantenha a renderização leve para GPU (`.tv-body`) e evite emojis Unicode 9+ (ex.: `🥂`, `📱`, `⏱️`) que viram `▯` em Smart TVs LG antigas.
- Use Broadcast instantâneo (`room_sync`) no tópico `realtime:leilao-sync-<code>` (compatível com WebSocket Phoenix `vsn=1.0.0` em `tv.html` e `supabase-js` `vsn=2.0.0` em `shared.js`).
