-- =========================================================================
-- Leilão da Família Baia — Réveillon 2027 (Setup Completo Consolidado)
-- Combina as migrations 001 a 005 em um único script idempotente.
-- Projeto dedicado: Leilao-Familia-Baia (lkojrehlklcwfycrhgzq)
-- Sem segredos ou tokens neste arquivo.
-- =========================================================================

create table if not exists public.leilao_rooms (
  room_code text primary key check (room_code ~ '^[0-9]{4}$'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  starting_balance integer not null default 100 check (starting_balance >= 1 and starting_balance <= 1000000),
  current_lot_index integer not null default 0 check (current_lot_index >= 0),
  bidding_open boolean not null default true,
  current_bid integer not null default 0 check (current_bid >= 0),
  leader_id text,
  leader_name text not null default '',
  leader_type text,
  leader_co_id text,
  leader_co_name text not null default '',
  previous_bid_state jsonb,
  timer_duration integer not null default 30 check (timer_duration >= 5 and timer_duration <= 600),
  timer_end_at bigint,
  timer_paused_remaining integer,
  anti_sniping boolean not null default true,
  auction_started boolean not null default false,
  start_countdown_seconds integer not null default 30 check (start_countdown_seconds >= 0 and start_countdown_seconds <= 600),
  start_countdown_end_at bigint,
  recent_bids jsonb not null default '[]'::jsonb,
  lots jsonb not null default '[]'::jsonb,
  players jsonb not null default '{}'::jsonb,
  entries_locked boolean not null default true,
  pending_join_requests jsonb not null default '{}'::jsonb
);

alter table public.leilao_rooms
  add column if not exists entries_locked boolean not null default true,
  add column if not exists pending_join_requests jsonb not null default '{}'::jsonb;

alter table public.leilao_rooms
  alter column entries_locked set default true;

create table if not exists public.leilao_room_secrets (
  room_code text primary key references public.leilao_rooms(room_code) on delete cascade,
  host_pin text not null check (host_pin ~ '^[0-9]{4}$'),
  secret_lots jsonb not null default '[]'::jsonb
);

-- =========================================================================
-- RLS, Permissões (Data API) e Realtime
-- =========================================================================

grant usage on schema public to anon, authenticated;

alter table public.leilao_rooms enable row level security;
alter table public.leilao_rooms replica identity full;

revoke all on table public.leilao_rooms from public, anon, authenticated;
grant select on table public.leilao_rooms to anon, authenticated;

drop policy if exists "leilao_rooms_public_select" on public.leilao_rooms;
create policy "leilao_rooms_public_select"
  on public.leilao_rooms
  for select
  to anon, authenticated
  using (true);

alter table public.leilao_room_secrets enable row level security;
revoke all on table public.leilao_room_secrets from public, anon, authenticated;

do $$
begin
  if not exists (
    select 1
    from pg_publication_tables
    where pubname = 'supabase_realtime'
      and schemaname = 'public'
      and tablename = 'leilao_rooms'
  ) then
    alter publication supabase_realtime add table public.leilao_rooms;
  end if;
end $$;

-- =========================================================================
-- Funções RPC (todas com search_path fixo '')
-- =========================================================================

create or replace function public.leilao_mask_lots(p_lots jsonb)
returns jsonb
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_result jsonb := '[]'::jsonb;
  v_elem jsonb;
  v_revealed boolean;
begin
  if p_lots is null or jsonb_typeof(p_lots) <> 'array' then
    return '[]'::jsonb;
  end if;

  for v_elem in select value from jsonb_array_elements(p_lots)
  loop
    v_revealed := coalesce((v_elem->>'revealed')::boolean, false);
    if v_revealed then
      v_result := v_result || jsonb_build_array(v_elem);
    else
      v_result := v_result || jsonb_build_array(
        jsonb_build_object(
          'id', v_elem->'id',
          'secretItem', '',
          'type', 'hidden',
          'clue', coalesce(v_elem->>'clue', ''),
          'revealed', false,
          'status', coalesce(v_elem->>'status', 'pending'),
          'soldPrice', coalesce((v_elem->>'soldPrice')::integer, 0),
          'winnerName', coalesce(v_elem->>'winnerName', ''),
          'winnerId', v_elem->'winnerId',
          'winnerCoId', v_elem->'winnerCoId',
          'recentBids', coalesce(v_elem->'recentBids', '[]'::jsonb),
          'draftState', v_elem->'draftState'
        )
      );
    end if;
  end loop;

  return v_result;
end;
$$;

revoke all on function public.leilao_mask_lots(jsonb) from public, anon, authenticated;

create or replace function public.leilao_create_room(
  p_host_pin text default null,
  p_default_lots jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code text;
  v_pin text;
  v_attempts integer := 0;
  v_lots jsonb := '[]'::jsonb;
  v_elem jsonb;
  v_idx integer := 0;
  v_room public.leilao_rooms;
  v_now bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint;
begin
  if p_host_pin is null or btrim(p_host_pin) = '' then
    v_pin := lpad((floor(random() * 10000))::integer::text, 4, '0');
  elsif btrim(p_host_pin) ~ '^[0-9]{4}$' then
    v_pin := btrim(p_host_pin);
  else
    raise exception 'PIN_FORMATO_INVALIDO: Informe exatamente 4 dígitos numéricos para o PIN.';
  end if;

  if p_default_lots is not null and jsonb_typeof(p_default_lots) = 'array' then
    for v_elem in select value from jsonb_array_elements(p_default_lots)
    loop
      v_idx := v_idx + 1;
      v_lots := v_lots || jsonb_build_array(
        jsonb_build_object(
          'id', coalesce(v_elem->'id', to_jsonb(v_idx)),
          'secretItem', left(btrim(coalesce(v_elem->>'secretItem', 'Prêmio surpresa')), 120),
          'type', case when coalesce(v_elem->>'type', 'good') = 'prank' then 'prank' else 'good' end,
          'clue', left(btrim(coalesce(v_elem->>'clue', 'Pista secreta')), 400),
          'revealed', false,
          'status', 'pending',
          'soldPrice', 0,
          'winnerName', ''
        )
      );
    end loop;
  end if;

  loop
    v_attempts := v_attempts + 1;
    v_code := (1000 + floor(random() * 9000))::integer::text;
    begin
      insert into public.leilao_rooms (
        room_code, starting_balance, current_lot_index, bidding_open, current_bid,
        timer_duration, timer_end_at, timer_paused_remaining, anti_sniping,
        auction_started, start_countdown_seconds, start_countdown_end_at,
        recent_bids, lots, players, entries_locked, pending_join_requests
      ) values (
        v_code, 100, 0, true, 0, 30, null, 30000, true,
        false, 30, null,
        '[]'::jsonb, public.leilao_mask_lots(v_lots), '{}'::jsonb, true, '{}'::jsonb
      )
      returning * into v_room;

      insert into public.leilao_room_secrets (room_code, host_pin, secret_lots)
      values (v_code, v_pin, v_lots);

      exit;
    exception when unique_violation then
      if v_attempts >= 25 then
        raise exception 'LIMITE_TENTATIVAS: Não foi possível gerar um código de sala único.';
      end if;
    end;
  end loop;

  return jsonb_build_object(
    'room_code', v_code,
    'host_pin', v_pin,
    'room', to_jsonb(v_room),
    'secret_lots', v_lots,
    'server_now_ms', v_now
  );
end;
$$;

revoke all on function public.leilao_create_room(text, jsonb) from public;
grant execute on function public.leilao_create_room(text, jsonb) to anon, authenticated;

create or replace function public.leilao_verify_host(
  p_room_code text,
  p_host_pin text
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
  v_now bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint;
begin
  select * into v_room from public.leilao_rooms where room_code = v_code;
  if not found then
    raise exception 'SALA_NAO_ENCONTRADA';
  end if;

  select * into v_secret from public.leilao_room_secrets where room_code = v_code;
  if not found or v_secret.host_pin <> v_pin then
    raise exception 'PIN_INVALIDO';
  end if;

  return jsonb_build_object(
    'room', to_jsonb(v_room),
    'secret_lots', v_secret.secret_lots,
    'server_now_ms', v_now
  );
end;
$$;

revoke all on function public.leilao_verify_host(text, text) from public;
grant execute on function public.leilao_verify_host(text, text) to anon, authenticated;

create or replace function public.leilao_get_room(p_room_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code text := btrim(coalesce(p_room_code, ''));
  v_room public.leilao_rooms;
  v_now bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint;
begin
  select * into v_room from public.leilao_rooms where room_code = v_code;
  if not found then
    raise exception 'SALA_NAO_ENCONTRADA';
  end if;

  return jsonb_build_object(
    'room', to_jsonb(v_room),
    'server_now_ms', v_now
  );
end;
$$;

revoke all on function public.leilao_get_room(text) from public;
grant execute on function public.leilao_get_room(text) to anon, authenticated;

create or replace function public.leilao_normalize_name(p_name text)
returns text
language sql
immutable
set search_path = ''
as $$
  select translate(
    lower(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g')),
    'áàâãäéèêëíìîïóòôõöúùûüçñ',
    'aaaaaeeeeiiiiooooouuuucn'
  );
$$;

revoke all on function public.leilao_normalize_name(text) from public, anon, authenticated;

create or replace function public.leilao_join_player(
  p_room_code text,
  p_player_id text,
  p_name text,
  p_avatar text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_code text := btrim(coalesce(p_room_code, ''));
  v_pid text := btrim(coalesce(p_player_id, ''));
  v_name text := left(regexp_replace(btrim(coalesce(p_name, '')), '\s+', ' ', 'g'), 24);
  v_norm_name text := public.leilao_normalize_name(v_name);
  v_avatar text := left(btrim(coalesce(p_avatar, '🥂')), 8);
  v_room public.leilao_rooms;
  v_players jsonb;
  v_pending jsonb;
  v_existing jsonb;
  v_match_id text;
  v_match_player jsonb;
  v_final_pid text;
  v_reconnected boolean := false;
  v_device_locked boolean := false;
  v_pending_approval boolean := false;
  v_clean_pending jsonb := '{}'::jsonb;
  v_pk text;
  v_pv jsonb;
  v_now bigint := (extract(epoch from clock_timestamp()) * 1000)::bigint;
begin
  if v_pid = '' or length(v_pid) > 80 then
    raise exception 'ID_INVALIDO';
  end if;
  if v_norm_name = '' then
    raise exception 'NOME_OBRIGATORIO';
  end if;
  if v_avatar = '' then
    v_avatar := '🥂';
  end if;

  select * into v_room
  from public.leilao_rooms
  where room_code = v_code
  for update;

  if not found then
    raise exception 'SALA_NAO_ENCONTRADA';
  end if;

  v_players := coalesce(v_room.players, '{}'::jsonb);
  v_pending := coalesce(v_room.pending_join_requests, '{}'::jsonb);

  select key, value
  into v_match_id, v_match_player
  from jsonb_each(v_players)
  where public.leilao_normalize_name(value->>'name') = v_norm_name
  limit 1;

  if v_players ? v_pid then
    -- Aparelho já vinculado a um participante nesta sala: nunca permite criar outro ou trocar de nome
    v_existing := v_players -> v_pid;
    if public.leilao_normalize_name(v_existing->>'name') <> v_norm_name then
      v_final_pid := v_pid;
      v_reconnected := true;
      v_device_locked := true;
      v_pending_approval := false;
    else
      v_existing := v_existing || jsonb_build_object('avatar', v_avatar);
      v_players := jsonb_set(v_players, array[v_pid], v_existing, true);
      v_final_pid := v_pid;
      v_reconnected := false;
      v_device_locked := false;
      v_pending_approval := false;
    end if;
    v_pending := v_pending - v_pid;
  elsif v_match_id is not null then
    -- Participante existente reconectando (mesmo com sala trancada ou cache limpo): preserva saldo real e bloqueio
    v_existing := v_match_player || jsonb_build_object('avatar', v_avatar, 'type', 'phone');
    v_players := jsonb_set(v_players, array[v_match_id], v_existing, true);
    v_pending := v_pending - v_pid;
    v_final_pid := v_match_id;
    v_reconnected := true;
    v_device_locked := false;
    v_pending_approval := false;
  elsif coalesce(v_room.entries_locked, false) then
    -- Sala trancada (Porteiro ativo): envia pedido para aprovação do leiloeiro em 1 clique
    for v_pk, v_pv in select key, value from jsonb_each(v_pending)
    loop
      if public.leilao_normalize_name(v_pv->>'name') <> v_norm_name then
        v_clean_pending := jsonb_set(v_clean_pending, array[v_pk], v_pv, true);
      end if;
    end loop;
    v_pending := jsonb_set(
      v_clean_pending,
      array[v_pid],
      jsonb_build_object(
        'id', v_pid,
        'name', v_name,
        'avatar', v_avatar,
        'requestedAt', v_now
      ),
      true
    );
    update public.leilao_rooms
    set pending_join_requests = v_pending,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

    return jsonb_build_object(
      'room', to_jsonb(v_room),
      'player_id', v_pid,
      'reconnected', false,
      'device_locked', false,
      'pending_approval', true,
      'server_now_ms', v_now
    );
  else
    -- Sala aberta: novo participante entra direto
    v_players := jsonb_set(
      v_players,
      array[v_pid],
      jsonb_build_object(
        'id', v_pid,
        'name', v_name,
        'avatar', v_avatar,
        'balance', v_room.starting_balance,
        'wins', 0,
        'blocked', false,
        'type', 'phone',
        'joinedAt', v_now
      ),
      true
    );
    v_pending := v_pending - v_pid;
    v_final_pid := v_pid;
    v_reconnected := false;
    v_device_locked := false;
    v_pending_approval := false;
  end if;

  update public.leilao_rooms
  set players = v_players,
      pending_join_requests = v_pending,
      updated_at = now()
  where room_code = v_code
  returning * into v_room;

  return jsonb_build_object(
    'room', to_jsonb(v_room),
    'player_id', v_final_pid,
    'reconnected', v_reconnected,
    'device_locked', v_device_locked,
    'pending_approval', v_pending_approval,
    'server_now_ms', v_now
  );
end;
$$;

revoke all on function public.leilao_join_player(text, text, text, text) from public;
grant execute on function public.leilao_join_player(text, text, text, text) to anon, authenticated;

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

  if not v_room.auction_started then
    if v_room.start_countdown_end_at is null or v_now < v_room.start_countdown_end_at then
      raise exception 'LEILAO_NAO_INICIADO';
    end if;
  end if;

  if v_co_id is not null and v_co_id = v_pid then
    raise exception 'CONSORCIO_INVALIDO';
  end if;

  v_p1 := v_room.players -> v_pid;
  if v_p1 is null then
    raise exception 'PARTICIPANTE_NAO_ENCONTRADO';
  end if;

  if coalesce((v_p1->>'blocked')::boolean, false) then
    raise exception 'PARTICIPANTE_BLOQUEADO';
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
    if coalesce((v_p2->>'blocked')::boolean, false) then
      raise exception 'SOCIO_BLOQUEADO';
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
        'at', v_now,
        'leaderId', v_pid,
        'leaderName', coalesce(v_p1->>'avatar', '🥂') || ' ' || coalesce(v_p1->>'name', ''),
        'leaderType', coalesce(v_p1->>'type', 'phone'),
        'leaderCoId', v_co_id,
        'leaderCoName', case
          when v_p2 is not null then coalesce(v_p2->>'avatar', '🥂') || ' ' || coalesce(v_p2->>'name', '')
          else ''
        end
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
  set auction_started = true,
      start_countdown_end_at = null,
      previous_bid_state = v_prev_state,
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
  v_new_blocked boolean;
  v_new_locked boolean;
  v_pending jsonb;
  v_req jsonb;
  v_seconds integer;
  v_auto_start boolean;
  v_rem bigint;
  v_pid text;
  v_name text;
  v_bal integer;
  v_elem jsonb;
  v_old_lot jsonb;
  v_cur_lot jsonb;
  v_draft jsonb;
  v_next_bids jsonb;
  v_top_bid jsonb;
  v_is_expired boolean;
  v_is_live boolean;
  v_frozen_rem integer;
  v_new_full_lots jsonb;
  v_clean_lots jsonb;
  v_new_players jsonb;
  v_clear_leader boolean;
  v_new_leader_name text;
  v_new_co_name text;
  v_d_elem jsonb;
  v_d_draft jsonb;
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
  v_pending := coalesce(v_room.pending_join_requests, '{}'::jsonb);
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

  elsif p_action = 'set_start_countdown' then
    v_seconds := greatest(0, least(coalesce((p_payload->>'seconds')::integer, 30), 600));
    update public.leilao_rooms
    set start_countdown_seconds = v_seconds,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'begin_start_countdown' then
    v_seconds := greatest(0, least(coalesce((p_payload->>'seconds')::integer, v_room.start_countdown_seconds, 30), 600));
    if v_seconds <= 0 then
      update public.leilao_rooms
      set auction_started = true,
          start_countdown_seconds = 0,
          start_countdown_end_at = null,
          entries_locked = case when v_room.current_lot_index = 0 then true else entries_locked end,
          updated_at = now()
      where room_code = v_code
      returning * into v_room;
    else
      update public.leilao_rooms
      set auction_started = false,
          start_countdown_seconds = v_seconds,
          start_countdown_end_at = v_now + (v_seconds * 1000)::bigint,
          entries_locked = case when v_room.current_lot_index = 0 then true else entries_locked end,
          updated_at = now()
      where room_code = v_code
      returning * into v_room;
    end if;

  elsif p_action = 'cancel_start_countdown' then
    update public.leilao_rooms
    set auction_started = false,
        start_countdown_end_at = null,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'start_auction_now' then
    update public.leilao_rooms
    set auction_started = true,
        start_countdown_end_at = null,
        entries_locked = case when v_room.current_lot_index = 0 then true else entries_locked end,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'toggle_entries_lock' then
    if p_payload ? 'locked' then
      v_new_locked := coalesce((p_payload->>'locked')::boolean, false);
    else
      v_new_locked := not coalesce(v_room.entries_locked, false);
    end if;
    update public.leilao_rooms
    set entries_locked = v_new_locked,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'approve_join_request' then
    v_pid := btrim(coalesce(p_payload->>'playerId', ''));
    v_req := v_pending -> v_pid;
    if v_req is null then
      raise exception 'PEDIDO_NAO_ENCONTRADO';
    end if;
    v_name := left(regexp_replace(btrim(coalesce(v_req->>'name', '')), '\s+', ' ', 'g'), 24);
    if public.leilao_normalize_name(v_name) = '' then
      update public.leilao_rooms set pending_join_requests = v_pending - v_pid, updated_at = now() where room_code = v_code returning * into v_room;
      raise exception 'NOME_OBRIGATORIO';
    end if;
    if exists (
      select 1
      from jsonb_each(v_players)
      where public.leilao_normalize_name(value->>'name') = public.leilao_normalize_name(v_name)
    ) then
      update public.leilao_rooms set pending_join_requests = v_pending - v_pid, updated_at = now() where room_code = v_code returning * into v_room;
      raise exception 'NOME_JA_EXISTE';
    end if;

    v_players := jsonb_set(
      v_players,
      array[v_pid],
      jsonb_build_object(
        'id', v_pid,
        'name', v_name,
        'avatar', coalesce(nullif(btrim(coalesce(v_req->>'avatar', '')), ''), '🥂'),
        'balance', v_room.starting_balance,
        'wins', 0,
        'blocked', false,
        'type', 'phone',
        'joinedAt', v_now
      ),
      true
    );

    update public.leilao_rooms
    set players = v_players,
        pending_join_requests = v_pending - v_pid,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'reject_join_request' then
    v_pid := btrim(coalesce(p_payload->>'playerId', ''));
    update public.leilao_rooms
    set pending_join_requests = v_pending - v_pid,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'undo_bid' then
    v_next_bids := case
      when jsonb_typeof(coalesce(v_room.recent_bids, '[]'::jsonb)) = 'array'
           and jsonb_array_length(coalesce(v_room.recent_bids, '[]'::jsonb)) > 0
        then coalesce(v_room.recent_bids, '[]'::jsonb) - 0
      else '[]'::jsonb
    end;
    if jsonb_array_length(v_next_bids) > 0 then
      v_top_bid := v_next_bids -> 0;
    else
      v_top_bid := null;
    end if;

    if v_top_bid is not null and nullif(coalesce(v_top_bid->>'leaderId', ''), '') is not null then
      update public.leilao_rooms
      set current_bid = coalesce((v_top_bid->>'amount')::integer, 0),
          leader_id = nullif(v_top_bid->>'leaderId', ''),
          leader_name = coalesce(v_top_bid->>'leaderName', v_top_bid->>'bidderName', ''),
          leader_type = nullif(v_top_bid->>'leaderType', ''),
          leader_co_id = nullif(v_top_bid->>'leaderCoId', ''),
          leader_co_name = coalesce(v_top_bid->>'leaderCoName', ''),
          previous_bid_state = null,
          recent_bids = v_next_bids,
          updated_at = now()
      where room_code = v_code
      returning * into v_room;
    elsif v_room.previous_bid_state is not null then
      update public.leilao_rooms
      set current_bid = coalesce((v_room.previous_bid_state->>'currentBid')::integer, 0),
          leader_id = nullif(v_room.previous_bid_state->>'leaderId', ''),
          leader_name = coalesce(v_room.previous_bid_state->>'leaderName', ''),
          leader_type = nullif(v_room.previous_bid_state->>'leaderType', ''),
          leader_co_id = nullif(v_room.previous_bid_state->>'leaderCoId', ''),
          leader_co_name = coalesce(v_room.previous_bid_state->>'leaderCoName', ''),
          previous_bid_state = null,
          recent_bids = v_next_bids,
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

    v_lot := (v_lot - 'draftState') || jsonb_build_object(
      'status', 'sold',
      'soldPrice', v_room.current_bid,
      'winnerName', v_winner_full,
      'winnerId', v_room.leader_id,
      'winnerCoId', v_room.leader_co_id,
      'recentBids', coalesce(v_room.recent_bids, '[]'::jsonb)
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
    if v_new_idx = v_idx then
      return jsonb_build_object(
        'room', to_jsonb(v_room),
        'secret_lots', v_secret_lots,
        'server_now_ms', v_now
      );
    end if;

    -- Salva o estado completo (lances, líder, histórico e relógio) do lote que está saindo
    v_cur_lot := v_lots -> v_idx;
    if v_cur_lot is not null and coalesce(v_cur_lot->>'status', 'pending') <> 'sold' then
      v_is_live := coalesce(v_room.auction_started, false)
                   or (v_room.start_countdown_end_at is not null and v_now >= v_room.start_countdown_end_at);
      v_is_expired := v_room.timer_end_at is not null and v_now >= v_room.timer_end_at;
      v_frozen_rem := case
        when v_is_expired then 0
        when v_room.timer_end_at is not null then greatest(1000, (v_room.timer_end_at - v_now))::integer
        else coalesce(v_room.timer_paused_remaining, v_room.timer_duration * 1000)
      end;

      if v_is_live or v_room.current_bid > 0 or jsonb_array_length(coalesce(v_room.recent_bids, '[]'::jsonb)) > 0 or v_is_expired then
        v_draft := jsonb_build_object(
          'auctionStarted', v_is_live,
          'currentBid', v_room.current_bid,
          'leaderId', v_room.leader_id,
          'leaderName', v_room.leader_name,
          'leaderType', v_room.leader_type,
          'leaderCoId', v_room.leader_co_id,
          'leaderCoName', v_room.leader_co_name,
          'previousBidState', v_room.previous_bid_state,
          'recentBids', coalesce(v_room.recent_bids, '[]'::jsonb),
          'timerPausedRemaining', v_frozen_rem,
          'timerExpired', v_is_expired
        );
        v_cur_lot := jsonb_set(v_cur_lot, '{draftState}', v_draft, true);
      else
        v_cur_lot := v_cur_lot - 'draftState';
      end if;
      v_lots := jsonb_set(v_lots, array[v_idx::text], v_cur_lot, true);
    end if;

    v_lot := v_lots -> v_new_idx;
    if coalesce(v_lot->>'status', 'pending') = 'sold' then
      update public.leilao_rooms
      set lots = v_lots,
          current_lot_index = v_new_idx,
          auction_started = true,
          start_countdown_end_at = null,
          bidding_open = false,
          current_bid = coalesce((v_lot->>'soldPrice')::integer, 0),
          leader_id = nullif(coalesce(v_lot->>'winnerId', ''), ''),
          leader_name = coalesce(v_lot->>'winnerName', ''),
          leader_type = null,
          leader_co_id = nullif(coalesce(v_lot->>'winnerCoId', ''), ''),
          leader_co_name = '',
          previous_bid_state = null,
          recent_bids = coalesce(v_lot->'recentBids', '[]'::jsonb),
          timer_end_at = null,
          timer_paused_remaining = v_room.timer_duration * 1000,
          updated_at = now()
      where room_code = v_code
      returning * into v_room;
    elsif (v_lot ? 'draftState') and jsonb_typeof(v_lot->'draftState') = 'object' then
      v_draft := v_lot->'draftState';
      v_is_expired := coalesce((v_draft->>'timerExpired')::boolean, false);
      update public.leilao_rooms
      set lots = v_lots,
          current_lot_index = v_new_idx,
          auction_started = coalesce((v_draft->>'auctionStarted')::boolean, false),
          start_countdown_end_at = null,
          bidding_open = true,
          current_bid = coalesce((v_draft->>'currentBid')::integer, 0),
          leader_id = nullif(coalesce(v_draft->>'leaderId', ''), ''),
          leader_name = coalesce(v_draft->>'leaderName', ''),
          leader_type = nullif(coalesce(v_draft->>'leaderType', ''), ''),
          leader_co_id = nullif(coalesce(v_draft->>'leaderCoId', ''), ''),
          leader_co_name = coalesce(v_draft->>'leaderCoName', ''),
          previous_bid_state = v_draft->'previousBidState',
          recent_bids = coalesce(v_draft->'recentBids', '[]'::jsonb),
          timer_end_at = case when v_is_expired then v_now - 1 else null end,
          timer_paused_remaining = case
            when v_is_expired then 0
            else coalesce((v_draft->>'timerPausedRemaining')::integer, v_room.timer_duration * 1000)
          end,
          updated_at = now()
      where room_code = v_code
      returning * into v_room;
    else
      update public.leilao_rooms
      set lots = v_lots,
          current_lot_index = v_new_idx,
          auction_started = false,
          start_countdown_end_at = null,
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
    end if;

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
      if v_room.timer_end_at <= v_now then
        -- Tempo já expirou: reinicia com a duração padrão em vez de pausar zerado
        update public.leilao_rooms
        set timer_end_at = v_now + (v_room.timer_duration * 1000)::bigint,
            timer_paused_remaining = null,
            updated_at = now()
        where room_code = v_code
        returning * into v_room;
      else
        v_rem := greatest(1000, v_room.timer_end_at - v_now);
        update public.leilao_rooms
        set timer_end_at = null,
            timer_paused_remaining = v_rem::integer,
            updated_at = now()
        where room_code = v_code
        returning * into v_room;
      end if;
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
    v_name := left(regexp_replace(btrim(coalesce(p_payload->>'name', '')), '\s+', ' ', 'g'), 24);
    if public.leilao_normalize_name(v_name) = '' then
      raise exception 'NOME_OBRIGATORIO';
    end if;
    if exists (
      select 1
      from jsonb_each(v_players)
      where public.leilao_normalize_name(value->>'name') = public.leilao_normalize_name(v_name)
    ) then
      raise exception 'NOME_JA_EXISTE';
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
    v_new_leader_name := v_room.leader_name;
    v_new_co_name := v_room.leader_co_name;
    if p_payload ? 'name' and btrim(coalesce(p_payload->>'name', '')) <> '' then
      v_name := left(regexp_replace(btrim(p_payload->>'name'), '\s+', ' ', 'g'), 24);
      if exists (
        select 1
        from jsonb_each(v_players)
        where key <> v_pid
          and public.leilao_normalize_name(value->>'name') = public.leilao_normalize_name(v_name)
      ) then
        raise exception 'NOME_JA_EXISTE';
      end if;
      v_p1 := jsonb_set(v_p1, '{name}', to_jsonb(v_name), true);
      if v_room.leader_id = v_pid then
        v_new_leader_name := coalesce(v_p1->>'avatar', '🥂') || ' ' || v_name;
      end if;
      if v_room.leader_co_id = v_pid then
        v_new_co_name := coalesce(v_p1->>'avatar', '🥂') || ' ' || v_name;
      end if;
    end if;
    if p_payload ? 'blocked' then
      v_new_blocked := coalesce((p_payload->>'blocked')::boolean, false);
      v_p1 := jsonb_set(v_p1, '{blocked}', to_jsonb(v_new_blocked), true);
    end if;
    v_players := jsonb_set(v_players, array[v_pid], v_p1, true);

    update public.leilao_rooms
    set players = v_players,
        leader_name = v_new_leader_name,
        leader_co_name = v_new_co_name,
        updated_at = now()
    where room_code = v_code
    returning * into v_room;

  elsif p_action = 'toggle_block_player' then
    v_pid := btrim(coalesce(p_payload->>'playerId', ''));
    if not (v_players ? v_pid) then
      raise exception 'PARTICIPANTE_NAO_ENCONTRADO';
    end if;
    v_p1 := v_players -> v_pid;
    if p_payload ? 'blocked' then
      v_new_blocked := coalesce((p_payload->>'blocked')::boolean, false);
    else
      v_new_blocked := not coalesce((v_p1->>'blocked')::boolean, false);
    end if;
    v_p1 := jsonb_set(v_p1, '{blocked}', to_jsonb(v_new_blocked), true);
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

    v_clean_lots := '[]'::jsonb;
    for v_d_elem in select value from jsonb_array_elements(v_lots)
    loop
      if (v_d_elem ? 'draftState') and jsonb_typeof(v_d_elem->'draftState') = 'object' then
        v_d_draft := v_d_elem->'draftState';
        if (v_d_draft->>'leaderId') = v_pid or (v_d_draft->>'leaderCoId') = v_pid then
          v_d_draft := v_d_draft || jsonb_build_object(
            'currentBid', 0,
            'leaderId', null,
            'leaderName', '',
            'leaderType', null,
            'leaderCoId', null,
            'leaderCoName', '',
            'previousBidState', null,
            'recentBids', '[]'::jsonb
          );
          v_d_elem := jsonb_set(v_d_elem, '{draftState}', v_d_draft, true);
        end if;
      end if;
      v_clean_lots := v_clean_lots || jsonb_build_array(v_d_elem);
    end loop;

    update public.leilao_rooms
    set lots = v_clean_lots,
        players = v_players,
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
          'winnerName', coalesce(v_old_lot->>'winnerName', ''),
          'winnerId', v_old_lot->'winnerId',
          'winnerCoId', v_old_lot->'winnerCoId',
          'recentBids', coalesce(v_old_lot->'recentBids', '[]'::jsonb),
          'draftState', v_old_lot->'draftState'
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
        (v_elem - 'draftState' - 'recentBids' - 'winnerId' - 'winnerCoId') || jsonb_build_object(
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
        v_p1 || jsonb_build_object('balance', v_room.starting_balance, 'wins', 0, 'blocked', false),
        true
      );
    end loop;

    update public.leilao_rooms
    set lots = public.leilao_mask_lots(v_secret_lots),
        players = v_new_players,
        current_lot_index = 0,
        auction_started = false,
        start_countdown_end_at = null,
        entries_locked = true,
        pending_join_requests = '{}'::jsonb,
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

notify pgrst, 'reload schema';
