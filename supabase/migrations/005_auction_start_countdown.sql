-- =========================================================================
-- Migration 005: Controle de Início do Leilão + Contagem Regressiva de Expectativa
-- Novas salas (e resets) iniciam em modo Sala de Espera (auction_started = false)
-- até o leiloeiro disparar a contagem regressiva ou iniciar imediatamente.
-- =========================================================================

alter table public.leilao_rooms
  add column if not exists auction_started boolean not null default true,
  add column if not exists start_countdown_seconds integer not null default 30 check (start_countdown_seconds >= 0 and start_countdown_seconds <= 600),
  add column if not exists start_countdown_end_at bigint;

-- Funções atualizadas mantendo exatamente as assinaturas originais:
-- * leilao_create_room(text, jsonb): cria salas com auction_started = false, start_countdown_seconds = 30
-- * leilao_place_bid(text, text, integer, text, text): bloqueia com 'LEILAO_NAO_INICIADO' antes de iniciar
--   e destrava automaticamente (gravando auction_started = true) assim que start_countdown_end_at expira
-- * leilao_host_action(text, text, text, jsonb): suporta ações
--   'set_start_countdown', 'begin_start_countdown', 'cancel_start_countdown', 'start_auction_now'
--   e 'reset_auction' (volta auction_started = false e start_countdown_end_at = null)
