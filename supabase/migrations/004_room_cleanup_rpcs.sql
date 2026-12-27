-- =========================================================================
-- Migration 004: Limpeza e Reset Total de Salas
-- leilao_list_rooms(), leilao_reset_all_rooms('ZERAR')
-- e ações delete_room / delete_other_rooms em leilao_host_action
-- =========================================================================

create or replace function public.leilao_list_rooms()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_result jsonb;
begin
  select coalesce(
    jsonb_agg(
      jsonb_build_object(
        'roomCode', r.room_code,
        'createdAt', r.created_at,
        'updatedAt', r.updated_at,
        'playerCount', (select count(*)::integer from jsonb_object_keys(coalesce(r.players, '{}'::jsonb))),
        'currentLotIndex', r.current_lot_index,
        'totalLots', case when jsonb_typeof(coalesce(r.lots, '[]'::jsonb)) = 'array' then jsonb_array_length(r.lots) else 0 end
      )
      order by r.updated_at desc
    ),
    '[]'::jsonb
  )
  into v_result
  from public.leilao_rooms r;

  return v_result;
end;
$$;

revoke all on function public.leilao_list_rooms() from public;
grant execute on function public.leilao_list_rooms() to anon, authenticated;

create or replace function public.leilao_reset_all_rooms(p_confirm text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_deleted integer := 0;
begin
  if upper(btrim(coalesce(p_confirm, ''))) <> 'ZERAR' then
    raise exception 'CONFIRMACAO_INVALIDA';
  end if;

  delete from public.leilao_rooms where room_code is not null;
  get diagnostics v_deleted = row_count;

  return jsonb_build_object(
    'deleted_count', v_deleted
  );
end;
$$;

revoke all on function public.leilao_reset_all_rooms(text) from public;
grant execute on function public.leilao_reset_all_rooms(text) to anon, authenticated;

create or replace function public.leilao_host_action(
  p_room_code text,
  p_host_pin text,
  p_action text,
  p_payload jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code text := btrim(coalesce(p_room_code, ''));
  v_pin text := btrim(coalesce(p_host_pin, ''));
  v_room public.leilao_rooms;
  v_secret public.leilao_room_secrets;
  v_secret_lots jsonb;
  v_lots jsonb;
  v_lot jsonb;
  v_secret_lot jsonb;
  v_players jsonb;
  v_idx integer;
  v_len integer;
  v_new_idx integer;
  v_p1 jsonb;
  v_p2 jsonb;
  v_p1_bal integer;
  v_p2_bal integer;
  v_h1 integer;
  v_h2 integer;
  v_pay1 integer;
  v_pay2 integer;
  v_winner_full text;
  v_new_revealed boolean;
  v_seconds integer;
  v_auto_start boolean;
  v_rem bigint;
  v_pid text;
  v_name text;
  v_bal integer;
  v_elem jsonb;
  v_old_lot jsonb;
  v_new_full_lots jsonb;
  v_new_players jsonb;
  v_clear_leader boolean;
  v_deleted integer := 0;
  v_now bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint;
begin
  select * into v_secret
  from public.leilao_room_secrets
  where room_code = v_code
  for update;

  if not found then
    raise exception 'SALA_NAO_ENCONTRADA';
  end if;

  if v_secret.host_pin <> v_pin then
    raise exception 'PIN_INVALIDO';
  end if;

  select * into v_room
  from public.leilao_rooms
  where room_code = v_code
  for update;

  v_secret_lots := coalesce(v_secret.secret_lots, '[]'::jsonb);
  v_lots := coalesce(v_room.lots, '[]'::jsonb);
  v_players := coalesce(v_room.players, '{}'::jsonb);
  v_idx := v_room.current_lot_index;
  v_len := jsonb_array_length(v_lots);

  if p_action = 'delete_room' then
    delete from public.leilao_rooms where room_code = v_code;
    return jsonb_build_object(
      'deleted', true,
      'room_code', v_code,
      'server_now_ms', v_now
    );

  elsif p_action = 'delete_other_rooms' then
    delete from public.leilao_rooms where room_code <> v_code;
    get diagnostics v_deleted = row_count;
    return jsonb_build_object(
      'deleted_count', v_deleted,
      'room', to_jsonb(v_room),
      'secret_lots', v_secret_lots,
      'server_now_ms', v_now
    );

  elsif p_action = 'undo_bid' then
    if v_room.previous_bid_state is not null then
      update public.leilao_rooms
      set current_bid = coalesce((v_room.previous_bid_state->>'currentBid')::integer, 0),
          leader_id = nullif(v_room.previous_bid_state->>'leaderId', ''),
          leader_name = coalesce(v_room.previous_bid_state->>'leaderName', ''),
          leader_type = nullif(v_room.previous_bid_state->>'leaderType', ''),
          leader_co_id = nullif(v_room.previous_bid_state->>'leaderCoId', ''),
          leader_co_name = coalesce(v_room.previous_bid_state->>'leaderCoName', ''),
          previous_bid_state = null,
          recent_bids = case
            when jsonb_typeof(coalesce(v_room.recent_bids, '[]'::jsonb)) = 'array'
                 and jsonb_array_length(coalesce(v_room.recent_bids, '[]'::jsonb)) > 0
              then coalesce(v_room.recent_bids, '[]'::jsonb) - 0
            else '[]'::jsonb
          end,
          updated_at = now()
      where room_code = v_code
      returning * into v_room;
    else
      update public.leilao_rooms
      set current_bid = 0,
          leader_id = null,
          leader_name = '',
          leader_type = null,
          leader_co_id = null,
          leader_co_name = '',
          previous_bid_state = null,
          recent_bids = '[]'::jsonb,
          updated_at = now()
      where room_code = v_code
      returning * into v_room;
    end if;

  elsif p_action = 'sell_lot' then
    v_lot := v_lots -> v_idx;
    if v_lot is null or coalesce(v_lot->>'status', 'pending') = 'sold' then
      raise exception 'LOTE_JA_VENDIDO';
    end if;
    if v_room.leader_id is null or v_room.current_bid <= 0 then
      raise exception 'SEM_LANCES';
    end if;

    v_p1 := v_players -> v_room.leader_id;
    if v_p1 is null then
      raise exception 'LIDER_NAO_ENCONTRADO';
    end if;
    v_p1_bal := greatest(0, coalesce((v_p1->>'balance')::integer, 0));

    if v_room.leader_co_id is not null and (v_players ? v_room.leader_co_id) then
      v_p2 := v_players -> v_room.leader_co_id;
      v_p2_bal := greatest(0, coalesce((v_p2->>'balance')::integer, 0));
      v_h1 := ceil(v_room.current_bid / 2.0)::integer;
      v_h2 := v_room.current_bid - v_h1;
      if v_p1_bal >= v_h1 and v_p2_bal >= v_h2 then
        v_pay1 := v_h1;
        v_pay2 := v_h2;
      elsif v_p1_bal < v_h1 then
        v_pay1 := v_p1_bal;
        v_pay2 := least(v_p2_bal, v_room.current_bid - v_p1_bal);
      else
        v_pay2 := v_p2_bal;
        v_pay1 := least(v_p1_bal, v_room.current_bid - v_p2_bal);
      end if;

      v_p1 := v_p1 || jsonb_build_object(
        'balance', greatest(0, v_p1_bal - v_pay1),
        'wins', coalesce((v_p1->>'wins')::integer, 0) + 1
      );
      v_p2 := v_p2 || jsonb_build_object(
        'balance', greatest(0, v_p2_bal - v_pay2),
        'wins', coalesce((v_p2->>'wins')::integer, 0) + 1
      );
      v_players := jsonb_set(v_players, array[v_room.leader_id], v_p1, true);
      v_players := jsonb_set(v_players, array[v_room.leader_co_id], v_p2, true);
      v_winner_full := v_room.leader_name || ' + ' || v_room.leader_co_name;
    else
      v_pay1 := least(v_p1_bal, v_room.current_bid);
      v_p1 := v_p1 || jsonb_build_object(
        'balance', greatest(0, v_p1_bal - v_pay1),
        'wins', coalesce((v_p1->>'wins')::integer, 0) + 1
      );
      v_players := jsonb_set(v_players, array[v_room.leader_id], v_p1, true);
      v_winner_full := v_room.leader_name;
    end if;

    v_lot := v_lot || jsonb_build_object(
      'status', 'sold',
      'soldPrice', v_room.current_bid,
      'winnerName', v_winner_full
    );
    v_lots := jsonb_set(v_lots, array[v_idx::text], v_lot, true);

    update public.leilao_rooms
    set lots = v_lots,
        players = v_players,
        bidding_open = false,
        timer_end_at = null,
        timer_paused_remaining = v_room.timer_duration * 1000,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'change_lot' then
    if v_len = 0 then
      raise exception 'SEM_LOTES';
    end if;
    v_new_idx := greatest(0, least(coalesce((p_payload->>'index')::integer, 0), v_len - 1));
    v_lot := v_lots -> v_new_idx;

    update public.leilao_rooms
    set current_lot_index = v_new_idx,
        bidding_open = coalesce(v_lot->>'status', 'pending') <> 'sold',
        current_bid = case when coalesce(v_lot->>'status', 'pending') = 'sold' then coalesce((v_lot->>'soldPrice')::integer, 0) else 0 end,
        leader_id = null,
        leader_name = case when coalesce(v_lot->>'status', 'pending') = 'sold' then coalesce(v_lot->>'winnerName', '') else '' end,
        leader_type = null,
        leader_co_id = null,
        leader_co_name = '',
        previous_bid_state = null,
        recent_bids = '[]'::jsonb,
        timer_end_at = null,
        timer_paused_remaining = v_room.timer_duration * 1000,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'toggle_reveal' then
    v_lot := v_lots -> v_idx;
    if v_lot is null then
      raise exception 'LOTE_NAO_ENCONTRADO';
    end if;

    v_new_revealed := not coalesce((v_lot->>'revealed')::boolean, false);

    v_secret_lot := null;
    for v_elem in select value from jsonb_array_elements(v_secret_lots)
    loop
      if (v_elem->>'id') = (v_lot->>'id') then
        v_secret_lot := v_elem;
        exit;
      end if;
    end loop;
    if v_secret_lot is null then
      v_secret_lot := v_secret_lots -> v_idx;
    end if;

    if v_new_revealed and v_secret_lot is not null then
      v_lot := v_lot || jsonb_build_object(
        'revealed', true,
        'secretItem', coalesce(v_secret_lot->>'secretItem', ''),
        'type', case when coalesce(v_secret_lot->>'type', 'good') = 'prank' then 'prank' else 'good' end
      );
    else
      v_lot := v_lot || jsonb_build_object(
        'revealed', false,
        'secretItem', '',
        'type', 'hidden'
      );
    end if;

    v_lots := jsonb_set(v_lots, array[v_idx::text], v_lot, true);

    if v_idx < jsonb_array_length(v_secret_lots) then
      v_secret_lots := jsonb_set(
        v_secret_lots,
        array[v_idx::text, 'revealed'],
        to_jsonb(v_new_revealed),
        true
      );
      update public.leilao_room_secrets
      set secret_lots = v_secret_lots
      where room_code = v_code;
    end if;

    update public.leilao_rooms
    set lots = v_lots,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'set_timer' then
    v_seconds := greatest(5, least(coalesce((p_payload->>'seconds')::integer, 30), 600));
    v_auto_start := coalesce((p_payload->>'autoStart')::boolean, false);

    update public.leilao_rooms
    set timer_duration = v_seconds,
        timer_end_at = case when v_auto_start then v_now + (v_seconds * 1000) else null end,
        timer_paused_remaining = case when v_auto_start then null else v_seconds * 1000 end,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'toggle_timer' then
    if v_room.timer_end_at is not null then
      v_rem := greatest(0, v_room.timer_end_at - v_now);
      update public.leilao_rooms
      set timer_end_at = null,
          timer_paused_remaining = v_rem::integer,
          updated_at = now()
      where room_code = v_code
      returning * into v_room;
    else
      v_rem := case
        when coalesce(v_room.timer_paused_remaining, 0) > 0 then v_room.timer_paused_remaining
        else v_room.timer_duration * 1000
      end;
      update public.leilao_rooms
      set timer_end_at = v_now + v_rem,
          timer_paused_remaining = null,
          updated_at = now()
      where room_code = v_code
      returning * into v_room;
    end if;

  elsif p_action = 'toggle_antisnipe' then
    update public.leilao_rooms
    set anti_sniping = not v_room.anti_sniping,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'add_manual_player' then
    v_name := left(btrim(coalesce(p_payload->>'name', '')), 24);
    if v_name = '' then
      raise exception 'NOME_OBRIGATORIO';
    end if;
    v_pid := 'manual_' || v_now::text || '_' || floor(random() * 1000)::integer::text;
    v_players := jsonb_set(
      v_players,
      array[v_pid],
      jsonb_build_object(
        'id', v_pid,
        'name', v_name,
        'avatar', '🏷️',
        'balance', v_room.starting_balance,
        'wins', 0,
        'type', 'manual',
        'joinedAt', v_now
      ),
      true
    );

    update public.leilao_rooms
    set players = v_players,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'update_player' then
    v_pid := btrim(coalesce(p_payload->>'playerId', ''));
    if not (v_players ? v_pid) then
      raise exception 'PARTICIPANTE_NAO_ENCONTRADO';
    end if;
    v_p1 := v_players -> v_pid;
    if p_payload ? 'balance' then
      v_bal := greatest(0, least(coalesce((p_payload->>'balance')::integer, 0), 1000000));
      v_p1 := jsonb_set(v_p1, '{balance}', to_jsonb(v_bal), true);
    end if;
    if p_payload ? 'name' and btrim(coalesce(p_payload->>'name', '')) <> '' then
      v_name := left(btrim(p_payload->>'name'), 24);
      v_p1 := jsonb_set(v_p1, '{name}', to_jsonb(v_name), true);
    end if;
    v_players := jsonb_set(v_players, array[v_pid], v_p1, true);

    update public.leilao_rooms
    set players = v_players,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'remove_player' then
    v_pid := btrim(coalesce(p_payload->>'playerId', ''));
    v_players := v_players - v_pid;
    v_clear_leader := v_room.bidding_open and (v_room.leader_id = v_pid or v_room.leader_co_id = v_pid);

    update public.leilao_rooms
    set players = v_players,
        current_bid = case when v_clear_leader then 0 else current_bid end,
        leader_id = case when v_clear_leader then null else leader_id end,
        leader_name = case when v_clear_leader then '' else leader_name end,
        leader_type = case when v_clear_leader then null else leader_type end,
        leader_co_id = case when v_clear_leader then null else leader_co_id end,
        leader_co_name = case when v_clear_leader then '' else leader_co_name end,
        previous_bid_state = case when v_clear_leader then null else previous_bid_state end,
        recent_bids = case when v_clear_leader then '[]'::jsonb else recent_bids end,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'set_starting_balance' then
    v_bal := greatest(1, least(coalesce((p_payload->>'balance')::integer, 100), 1000000));
    update public.leilao_rooms
    set starting_balance = v_bal,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'save_lots' then
    if not (p_payload ? 'lots') or jsonb_typeof(p_payload->'lots') <> 'array' or jsonb_array_length(p_payload->'lots') < 1 then
      raise exception 'LOTES_MINIMO_UM';
    end if;

    v_new_full_lots := '[]'::jsonb;
    v_new_idx := 0;
    for v_elem in select value from jsonb_array_elements(p_payload->'lots')
    loop
      v_new_idx := v_new_idx + 1;
      v_old_lot := null;
      for v_lot in select value from jsonb_array_elements(v_lots)
      loop
        if (v_lot->>'id') = (v_elem->>'id') then
          v_old_lot := v_lot;
          exit;
        end if;
      end loop;

      v_new_full_lots := v_new_full_lots || jsonb_build_array(
        jsonb_build_object(
          'id', coalesce(v_elem->'id', to_jsonb(v_now + v_new_idx)),
          'secretItem', left(btrim(coalesce(v_elem->>'secretItem', 'Prêmio surpresa')), 120),
          'type', case when coalesce(v_elem->>'type', 'good') = 'prank' then 'prank' else 'good' end,
          'clue', left(btrim(coalesce(v_elem->>'clue', 'Pista criativa!')), 400),
          'revealed', coalesce((v_old_lot->>'revealed')::boolean, false),
          'status', coalesce(v_old_lot->>'status', 'pending'),
          'soldPrice', coalesce((v_old_lot->>'soldPrice')::integer, 0),
          'winnerName', coalesce(v_old_lot->>'winnerName', '')
        )
      );
    end loop;

    v_secret_lots := v_new_full_lots;
    update public.leilao_room_secrets
    set secret_lots = v_secret_lots
    where room_code = v_code;

    v_new_idx := greatest(0, least(v_room.current_lot_index, jsonb_array_length(v_new_full_lots) - 1));
    v_lot := v_new_full_lots -> v_new_idx;

    update public.leilao_rooms
    set lots = public.leilao_mask_lots(v_new_full_lots),
        current_lot_index = v_new_idx,
        bidding_open = coalesce(v_lot->>'status', 'pending') <> 'sold',
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'reset_auction' then
    v_new_full_lots := '[]'::jsonb;
    for v_elem in select value from jsonb_array_elements(v_secret_lots)
    loop
      v_new_full_lots := v_new_full_lots || jsonb_build_array(
        v_elem || jsonb_build_object(
          'status', 'pending',
          'revealed', false,
          'soldPrice', 0,
          'winnerName', ''
        )
      );
    end loop;

    v_secret_lots := v_new_full_lots;
    update public.leilao_room_secrets
    set secret_lots = v_secret_lots
    where room_code = v_code;

    v_new_players := '{}'::jsonb;
    for v_pid, v_p1 in select key, value from jsonb_each(v_players)
    loop
      v_new_players := jsonb_set(
        v_new_players,
        array[v_pid],
        v_p1 || jsonb_build_object('balance', v_room.starting_balance, 'wins', 0),
        true
      );
    end loop;

    update public.leilao_rooms
    set lots = public.leilao_mask_lots(v_secret_lots),
        players = v_new_players,
        current_lot_index = 0,
        bidding_open = true,
        current_bid = 0,
        leader_id = null,
        leader_name = '',
        leader_type = null,
        leader_co_id = null,
        leader_co_name = '',
        previous_bid_state = null,
        recent_bids = '[]'::jsonb,
        timer_end_at = null,
        timer_paused_remaining = v_room.timer_duration * 1000,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  else
    raise exception 'ACAO_INVALIDA:%', p_action;
  end if;

  return jsonb_build_object(
    'room', to_jsonb(v_room),
    'secret_lots', v_secret_lots,
    'server_now_ms', v_now
  );
end;
$$;

revoke all on function public.leilao_host_action(text, text, text, jsonb) from public;
grant execute on function public.leilao_host_action(text, text, text, jsonb) to anon, authenticated;
