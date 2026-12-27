-- =========================================================================
-- Migration 003: Trava de tempo esgotado em leilao_place_bid (Opção 2)
-- Quando timer_end_at expira (00:00), novos lances são bloqueados no banco
-- até que o leiloeiro clique em VENDIDO! ou reinicie/resetar o cronômetro.
-- =========================================================================

create or replace function public.leilao_place_bid(
  p_room_code text,
  p_player_id text,
  p_amount integer,
  p_co_player_id text default null,
  p_host_pin text default null
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code text := btrim(coalesce(p_room_code, ''));
  v_pid text := btrim(coalesce(p_player_id, ''));
  v_co_id text := nullif(btrim(coalesce(p_co_player_id, '')), '');
  v_pin text := nullif(btrim(coalesce(p_host_pin, '')), '');
  v_room public.leilao_rooms;
  v_secret public.leilao_room_secrets;
  v_lot jsonb;
  v_p1 jsonb;
  v_p2 jsonb := null;
  v_max_bal integer;
  v_prev_state jsonb;
  v_new_timer_end bigint;
  v_remaining bigint;
  v_bidder_label text;
  v_recent_bids jsonb;
  v_now bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint;
begin
  if p_amount is null or p_amount <= 0 then
    raise exception 'VALOR_INVALIDO';
  end if;

  select * into v_room
  from public.leilao_rooms
  where room_code = v_code
  for update;

  if not found then
    raise exception 'SALA_NAO_ENCONTRADA';
  end if;

  if v_co_id is not null and v_co_id = v_pid then
    raise exception 'CONSORCIO_INVALIDO';
  end if;

  v_p1 := v_room.players -> v_pid;
  if v_p1 is null then
    raise exception 'PARTICIPANTE_NAO_ENCONTRADO';
  end if;

  if v_co_id is not null or coalesce(v_p1->>'type', 'phone') = 'manual' or v_pin is not null then
    select * into v_secret from public.leilao_room_secrets where room_code = v_code;
    if not found or v_pin is null or v_secret.host_pin <> v_pin then
      raise exception 'PIN_INVALIDO';
    end if;
  end if;

  if v_co_id is not null then
    v_p2 := v_room.players -> v_co_id;
    if v_p2 is null then
      raise exception 'SOCIO_NAO_ENCONTRADO';
    end if;
  end if;

  v_lot := v_room.lots -> v_room.current_lot_index;
  if v_lot is null or coalesce(v_lot->>'status', 'pending') = 'sold' or not v_room.bidding_open then
    raise exception 'LOTE_ENCERRADO';
  end if;

  if v_room.timer_end_at is not null and v_now >= v_room.timer_end_at then
    raise exception 'TEMPO_ESGOTADO';
  end if;

  if p_amount <= v_room.current_bid then
    raise exception 'LANCE_SUPERADO:%', v_room.current_bid;
  end if;

  v_max_bal := greatest(0, coalesce((v_p1->>'balance')::integer, 0))
             + case when v_p2 is not null then greatest(0, coalesce((v_p2->>'balance')::integer, 0)) else 0 end;

  if p_amount > v_max_bal then
    raise exception 'SALDO_INSUFICIENTE:%', v_max_bal;
  end if;

  v_prev_state := jsonb_build_object(
    'currentBid', v_room.current_bid,
    'leaderId', v_room.leader_id,
    'leaderName', v_room.leader_name,
    'leaderType', v_room.leader_type,
    'leaderCoId', v_room.leader_co_id,
    'leaderCoName', v_room.leader_co_name
  );

  v_bidder_label := coalesce(v_p1->>'avatar', '🥂') || ' ' || coalesce(v_p1->>'name', '')
    || case
         when v_p2 is not null then ' + ' || coalesce(v_p2->>'avatar', '🥂') || ' ' || coalesce(v_p2->>'name', '')
         else ''
       end;

  select coalesce(jsonb_agg(elem order by ord), '[]'::jsonb)
  into v_recent_bids
  from jsonb_array_elements(
    jsonb_build_array(
      jsonb_build_object(
        'amount', p_amount,
        'bidderName', v_bidder_label,
        'at', v_now
      )
    ) || case
           when jsonb_typeof(coalesce(v_room.recent_bids, '[]'::jsonb)) = 'array'
             then coalesce(v_room.recent_bids, '[]'::jsonb)
           else '[]'::jsonb
         end
  ) with ordinality as t(elem, ord)
  where ord <= 6;

  v_new_timer_end := v_room.timer_end_at;
  if v_room.anti_sniping and v_room.timer_end_at is not null then
    v_remaining := v_room.timer_end_at - v_now;
    if v_remaining > 0 and v_remaining < 5000 then
      v_new_timer_end := v_now + 5000;
    end if;
  end if;

  update public.leilao_rooms
  set previous_bid_state = v_prev_state,
      current_bid = p_amount,
      leader_id = v_pid,
      leader_name = coalesce(v_p1->>'avatar', '🥂') || ' ' || coalesce(v_p1->>'name', ''),
      leader_type = coalesce(v_p1->>'type', 'phone'),
      leader_co_id = v_co_id,
      leader_co_name = case
        when v_p2 is not null then coalesce(v_p2->>'avatar', '🥂') || ' ' || coalesce(v_p2->>'name', '')
        else ''
      end,
      recent_bids = v_recent_bids,
      timer_end_at = v_new_timer_end,
      updated_at = now()
  where room_code = v_code
  returning * into v_room;

  return jsonb_build_object(
    'room', to_jsonb(v_room),
    'server_now_ms', v_now
  );
end;
$$;

revoke all on function public.leilao_place_bid(text, text, integer, text, text) from public;
grant execute on function public.leilao_place_bid(text, text, integer, text, text) to anon, authenticated;
