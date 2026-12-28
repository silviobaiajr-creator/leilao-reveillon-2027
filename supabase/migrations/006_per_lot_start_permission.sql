-- =========================================================================
-- Migration 006: Permissão e Contagem Regressiva Antes de CADA Lote
-- Ao mudar de lote ('change_lot'), todo lote ainda não vendido inicia com
-- auction_started = false e start_countdown_end_at = null, exigindo que o
-- leiloeiro dê a permissão (com ou sem contagem regressiva) antes dos lances.
-- Lotes já vendidos mantêm auction_started = true ao voltar para exibição.
-- =========================================================================

-- A definição completa atualizada de public.leilao_host_action está em
-- supabase/SETUP_COMPLETO.sql (bloco elsif p_action = 'change_lot' then).
