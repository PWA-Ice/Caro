-- CARO ONLINE / Supabase SQL Editor
-- Chạy toàn bộ script một lần bằng tài khoản project owner.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default 'Người chơi',
  display_id text not null unique,
  avatar_url text,
  avatar_key text not null default 'avatar-1',
  role text not null default 'user' check (role in ('user','admin')),
  score integer not null default 1000,
  wins integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint display_id_format check (display_id ~ '^[A-Za-z0-9_]{3,20}$')
);

create table if not exists public.rooms (
  id uuid primary key default gen_random_uuid(),
  room_code text unique,
  status text not null default 'waiting' check (status in ('waiting','playing','finished','cancelled')),
  mode text not null default 'random' check (mode in ('random','private')),
  player_x uuid references public.profiles(id) on delete set null,
  player_o uuid references public.profiles(id) on delete set null,
  current_turn text not null default 'X' check (current_turn in ('X','O')),
  board jsonb not null default '[ [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null], [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null], [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null], [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null], [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null], [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null], [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null], [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null], [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null], [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null], [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null], [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null], [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null], [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null], [null,null,null,null,null,null,null,null,null,null,null,null,null,null,null] ]'::jsonb,
  turn_started_at timestamptz not null default now(),
  last_move jsonb,
  winner uuid references public.profiles(id) on delete set null,
  result jsonb,
  draw_offer_by uuid references public.profiles(id) on delete set null,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  finished_at timestamptz
);
create table if not exists public.moves (
  id bigint generated always as identity primary key,
  room_id uuid not null references public.rooms(id) on delete cascade,
  player_id uuid not null references public.profiles(id) on delete cascade,
  player text not null check (player in ('X','O')),
  row integer not null check (row between 0 and 14),
  col integer not null check (col between 0 and 14),
  created_at timestamptz not null default now(),
  unique(room_id,row,col)
);
create unique index if not exists profiles_display_id_ci_unique on public.profiles(lower(display_id));

create index if not exists rooms_waiting_idx on public.rooms(status,mode,created_at) where status='waiting';
create index if not exists moves_room_idx on public.moves(room_id,id);

-- Tạo profile tự động sau đăng ký Auth. Nếu display_id trùng, dùng hậu tố ngẫu nhiên an toàn.
create or replace function public.handle_new_user() returns trigger language plpgsql security definer set search_path=public as $$
declare v_id text; v_base text;
begin
  v_base := coalesce(nullif(new.raw_user_meta_data->>'display_id',''), split_part(new.email,'@',1));
  v_base := regexp_replace(v_base,'[^A-Za-z0-9_]','','g');
  v_base := left(coalesce(nullif(v_base,''),'player'),14);
  if length(v_base)<3 then v_base:=rpad(v_base,3,'x'); end if;
  v_id := v_base;
  while exists(select 1 from public.profiles where lower(display_id)=lower(v_id)) loop
    v_id := left(v_base,14) || '_' || upper(substr(encode(gen_random_bytes(3),'hex'),1,5));
  end loop;
  insert into public.profiles(id,full_name,display_id,avatar_key)
  values(new.id,coalesce(nullif(new.raw_user_meta_data->>'full_name',''),'Người chơi'),v_id,coalesce(nullif(new.raw_user_meta_data->>'avatar_key',''),'avatar-1'));
  return new;
end; $$;
drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile after insert on auth.users for each row execute procedure public.handle_new_user();

create or replace function public.set_updated_at() returns trigger language plpgsql as $$ begin new.updated_at=now(); return new; end; $$;
drop trigger if exists profiles_updated_at on public.profiles;
create trigger profiles_updated_at before update on public.profiles for each row execute procedure public.set_updated_at();

alter table public.profiles enable row level security;
alter table public.rooms enable row level security;
alter table public.moves enable row level security;
alter table public.rooms replica identity full;
alter table public.moves replica identity full;

drop policy if exists "profiles visible to everyone" on public.profiles;
create policy "profiles visible to everyone" on public.profiles for select to anon, authenticated using (true);
drop policy if exists "users update own profile" on public.profiles;
create policy "users update own profile" on public.profiles for update to authenticated using (id=auth.uid()) with check (id=auth.uid());
-- Không cho client tự sửa role/điểm/wins qua REST. RPC SECURITY DEFINER mới được sửa các cột này.
revoke update on public.profiles from anon, authenticated;
grant select on public.profiles to anon,authenticated;
grant update(full_name,display_id,avatar_url,avatar_key) on public.profiles to authenticated;

drop policy if exists "participants read rooms" on public.rooms;
create policy "participants read rooms" on public.rooms for select to authenticated using (player_x=auth.uid() or player_o=auth.uid());
drop policy if exists "participants read moves" on public.moves;
create policy "participants read moves" on public.moves for select to authenticated using (exists(select 1 from public.rooms r where r.id=room_id and (r.player_x=auth.uid() or r.player_o=auth.uid())));
revoke insert,update,delete on public.rooms from anon,authenticated;
revoke insert,update,delete on public.moves from anon,authenticated;
grant select on public.rooms,public.moves to authenticated;

-- Public leaderboard is sourced from profiles. Email is deliberately excluded from public view.
create or replace view public.leaderboard_public with (security_invoker=true) as
select id,full_name,display_id,avatar_url,score,wins from public.profiles;
grant select on public.leaderboard_public to anon,authenticated;
-- Admin view: underlying profiles table is visible by RLS, but email is joined from auth.users only in a protected function below.
create or replace view public.admin_users_view as
select p.id,p.full_name,p.display_id,p.avatar_url,p.score,p.wins,p.role,p.created_at,
       (select u.email from auth.users u where u.id=p.id) as email
from public.profiles p
where exists(select 1 from public.profiles me where me.id=auth.uid() and me.role='admin');
grant select on public.admin_users_view to authenticated;

create or replace function public.server_now() returns timestamptz language sql stable security definer set search_path=public as $$ select now(); $$;

create or replace function public.is_room_member(p_room uuid) returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.rooms where id=p_room and (player_x=auth.uid() or player_o=auth.uid())); $$;

create or replace function public._award_result(p_room uuid,p_winner uuid,p_draw boolean default false) returns void language plpgsql security definer set search_path=public as $$
declare r public.rooms;
begin
 select * into r from public.rooms where id=p_room for update;
 if r.status='finished' then return; end if;
 update public.rooms set status='finished',winner=p_winner,finished_at=now(),
   result=jsonb_build_object('winner_id',p_winner,'draw',p_draw,
     'winner_display_id',(select display_id from public.profiles where id=p_winner),
     'x_display_id',(select display_id from public.profiles where id=r.player_x),
     'o_display_id',(select display_id from public.profiles where id=r.player_o))
 where id=p_room;
 if r.mode='random' and r.player_x is not null and r.player_o is not null then
   if p_draw then
     update public.profiles set score=score+5 where id in (r.player_x,r.player_o);
   elsif p_winner=r.player_x then
     update public.profiles set score=score+20,wins=wins+1 where id=r.player_x;
     update public.profiles set score=greatest(0,score-10) where id=r.player_o;
   elsif p_winner=r.player_o then
     update public.profiles set score=score+20,wins=wins+1 where id=r.player_o;
     update public.profiles set score=greatest(0,score-10) where id=r.player_x;
   end if;
 end if;
end; $$;

create or replace function public.matchmake() returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); r public.rooms; v_room uuid;
begin
 if v_uid is null then raise exception 'Bạn cần đăng nhập để ghép trận.'; end if;
 perform pg_advisory_xact_lock(hashtext('caro-matchmaking'));
 -- Tìm và khóa một phòng chờ khác người tạo. SKIP LOCKED giúp nhiều yêu cầu đồng thời không lấy cùng phòng.
 select * into r from public.rooms where status='waiting' and mode='random' and player_x is not null and player_o is null and player_x<>v_uid order by created_at for update skip locked limit 1;
 if found then
   update public.rooms set player_o=v_uid,status='playing',current_turn='X',turn_started_at=now() where id=r.id and status='waiting' and player_o is null returning id into v_room;
   if v_room is not null then return jsonb_build_object('room_id',v_room,'status','playing'); end if;
 end if;
 -- Tránh người dùng tạo nhiều phòng chờ khi bấm liên tục.
 select id into v_room from public.rooms where status='waiting' and mode='random' and player_x=v_uid limit 1;
 if v_room is null then
   insert into public.rooms(mode,status,player_x,created_by) values('random','waiting',v_uid,v_uid) returning id into v_room;
 end if;
 return jsonb_build_object('room_id',v_room,'status','waiting');
end; $$;

create or replace function public.create_private_room() returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_code text; v_id uuid;
begin
 if v_uid is null then raise exception 'Bạn cần đăng nhập.'; end if;
 loop v_code:=upper(substr(encode(gen_random_bytes(6),'hex'),1,6)); exit when not exists(select 1 from public.rooms where room_code=v_code); end loop;
 insert into public.rooms(room_code,mode,status,player_x,created_by) values(v_code,'private','waiting',v_uid,v_uid) returning id into v_id;
 return jsonb_build_object('room_id',v_id,'room_code',v_code,'status','waiting');
end; $$;

create or replace function public.join_private_room(p_code text) returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); r public.rooms;
begin
 if v_uid is null then raise exception 'Bạn cần đăng nhập.'; end if;
 select * into r from public.rooms where room_code=upper(trim(p_code)) and status='waiting' and player_o is null for update;
 if not found then raise exception 'Mã phòng không tồn tại hoặc phòng đã đủ người.'; end if;
 if r.player_x=v_uid then raise exception 'Bạn không thể tự vào phòng của mình.'; end if;
 update public.rooms set player_o=v_uid,status='playing',current_turn='X',turn_started_at=now() where id=r.id and status='waiting' and player_o is null;
 return jsonb_build_object('room_id',r.id,'status','playing');
end; $$;

create or replace function public.cancel_waiting_room(p_room_id uuid) returns boolean language plpgsql security definer set search_path=public as $$
begin
 update public.rooms set status='cancelled' where id=p_room_id and status='waiting' and created_by=auth.uid();
 return found;
end; $$;

create or replace function public._has_five(p_board jsonb,p_row int,p_col int,p_piece text) returns boolean language plpgsql immutable as $$
declare dr int; dc int; n int; k int; rr int; cc int;
begin
 for dr,dc in select * from (values (1,0),(0,1),(1,1),(1,-1)) v(dr,dc) loop
   n:=1;
   for k in 1..4 loop rr:=p_row+dr*k; cc:=p_col+dc*k; if rr<0 or rr>14 or cc<0 or cc>14 or p_board->rr->>cc is distinct from p_piece then exit; end if; n:=n+1; end loop;
   for k in 1..4 loop rr:=p_row-dr*k; cc:=p_col-dc*k; if rr<0 or rr>14 or cc<0 or cc>14 or p_board->rr->>cc is distinct from p_piece then exit; end if; n:=n+1; end loop;
   if n>=5 then return true; end if;
 end loop;
 return false;
end; $$;

create or replace function public.play_move(p_room_id uuid,p_row int,p_col int) returns jsonb language plpgsql security definer set search_path=public as $$
declare r public.rooms; v_piece text; v_board jsonb; v_uid uuid:=auth.uid(); v_winner boolean;
begin
 if v_uid is null or p_row not between 0 and 14 or p_col not between 0 and 14 then raise exception 'Nước đi không hợp lệ.'; end if;
 select * into r from public.rooms where id=p_room_id for update;
 if not found or r.status<>'playing' then raise exception 'Ván đấu không còn hoạt động.'; end if;
 if v_uid not in (r.player_x,r.player_o) then raise exception 'Bạn không thuộc phòng này.'; end if;
 if now()>r.turn_started_at+interval '20 seconds' then raise exception 'Đã hết giờ lượt này. Đợi hệ thống chuyển lượt.'; end if;
 v_piece:=case when r.player_x=v_uid then 'X' else 'O' end;
 if r.current_turn<>v_piece then raise exception 'Chưa đến lượt của bạn.'; end if;
 if r.board->p_row->>p_col is not null then raise exception 'Ô này đã có quân.'; end if;
 v_board:=jsonb_set(r.board,array[p_row::text,p_col::text],to_jsonb(v_piece),false);
 insert into public.moves(room_id,player_id,player,row,col) values(p_room_id,v_uid,v_piece,p_row,p_col);
 v_winner:=public._has_five(v_board,p_row,p_col,v_piece);
 update public.rooms set board=v_board,current_turn=case when v_piece='X' then 'O' else 'X' end,turn_started_at=now(),last_move=jsonb_build_object('row',p_row,'col',p_col,'player',v_piece) where id=p_room_id;
 if v_winner then perform public._award_result(p_room_id,v_uid,false);
 elsif not exists(select 1 from jsonb_array_elements(v_board) as rows(rowdata) cross join lateral jsonb_array_elements(rows.rowdata) as cells(cell) where cells.cell='null'::jsonb) then perform public._award_result(p_room_id,null,true);
 end if;
 return jsonb_build_object('ok',true,'winner',v_winner,'board',v_board);
end; $$;

create or replace function public.advance_timeout(p_room_id uuid) returns jsonb language plpgsql security definer set search_path=public as $$
declare r public.rooms;
begin
 select * into r from public.rooms where id=p_room_id for update;
 if not found or r.status<>'playing' then return jsonb_build_object('changed',false); end if;
 if auth.uid() not in (r.player_x,r.player_o) then raise exception 'Bạn không thuộc phòng này.'; end if;
 if now()<r.turn_started_at+interval '20 seconds' then return jsonb_build_object('changed',false); end if;
 update public.rooms set current_turn=case when current_turn='X' then 'O' else 'X' end,turn_started_at=now() where id=p_room_id;
 return jsonb_build_object('changed',true);
end; $$;

create or replace function public.resign_room(p_room_id uuid) returns jsonb language plpgsql security definer set search_path=public as $$
declare r public.rooms; v_winner uuid;
begin
 select * into r from public.rooms where id=p_room_id for update;
 if r.status<>'playing' or auth.uid() not in (r.player_x,r.player_o) then raise exception 'Không thể xin thua ván này.'; end if;
 v_winner:=case when auth.uid()=r.player_x then r.player_o else r.player_x end;
 perform public._award_result(p_room_id,v_winner,false);
 return jsonb_build_object('ok',true,'winner_id',v_winner);
end; $$;

create or replace function public.offer_draw(p_room_id uuid) returns jsonb language plpgsql security definer set search_path=public as $$
declare r public.rooms;
begin
 select * into r from public.rooms where id=p_room_id for update;
 if r.status<>'playing' or auth.uid() not in (r.player_x,r.player_o) then raise exception 'Không thể cầu hòa.'; end if;
 update public.rooms set draw_offer_by=auth.uid() where id=p_room_id;
 return jsonb_build_object('ok',true);
end; $$;
create or replace function public.answer_draw(p_room_id uuid,p_accept boolean) returns jsonb language plpgsql security definer set search_path=public as $$
declare r public.rooms;
begin
 select * into r from public.rooms where id=p_room_id for update;
 if r.status<>'playing' or r.draw_offer_by is null or r.draw_offer_by=auth.uid() or auth.uid() not in (r.player_x,r.player_o) then raise exception 'Không có lời mời hòa hợp lệ.'; end if;
 if p_accept then perform public._award_result(p_room_id,null,true); else update public.rooms set draw_offer_by=null where id=p_room_id; end if;
 return jsonb_build_object('ok',true,'accepted',p_accept);
end; $$;

create or replace function public.undo_move(p_room_id uuid) returns jsonb language plpgsql security definer set search_path=public as $$
declare r public.rooms; m public.moves; v_board jsonb; v_turn text; v_count int;
begin
 select * into r from public.rooms where id=p_room_id for update;
 if r.status<>'playing' or auth.uid() not in (r.player_x,r.player_o) then raise exception 'Không thể hoàn tác.'; end if;
 select * into m from public.moves where room_id=p_room_id order by id desc limit 1 for update;
 if not found then raise exception 'Chưa có nước đi để hoàn tác.'; end if;
 -- Cho phép người chơi vừa đi hoặc đối thủ yêu cầu undo; thao tác được tuần tự hóa bằng khóa phòng.
 v_board:=jsonb_set(r.board,array[m.row::text,m.col::text],'null'::jsonb,false);
 v_turn:=m.player;
 delete from public.moves where id=m.id;
 select count(*) into v_count from public.moves where room_id=p_room_id;
 update public.rooms set board=v_board,current_turn=v_turn,turn_started_at=now(),last_move=(select jsonb_build_object('row',row,'col',col,'player',player) from public.moves where room_id=p_room_id order by id desc limit 1),winner=null,result=null,finished_at=null where id=p_room_id;
 return jsonb_build_object('ok',true,'board',v_board,'current_turn',v_turn);
end; $$;

create or replace function public.admin_set_role(p_user_id uuid,p_role text) returns boolean language plpgsql security definer set search_path=public as $$
begin
 if not exists(select 1 from public.profiles where id=auth.uid() and role='admin') then raise exception 'Chỉ admin được phép.'; end if;
 if p_role not in ('user','admin') then raise exception 'Vai trò không hợp lệ.'; end if;
 update public.profiles set role=p_role where id=p_user_id;
 return found;
end; $$;

-- RPC execute: chỉ authenticated (không cấp cho anon).
revoke all on function public.server_now() from public,anon; grant execute on function public.server_now() to authenticated;
revoke all on function public.matchmake() from public,anon; grant execute on function public.matchmake() to authenticated;
revoke all on function public.create_private_room() from public,anon; grant execute on function public.create_private_room() to authenticated;
revoke all on function public.join_private_room(text) from public,anon; grant execute on function public.join_private_room(text) to authenticated;
revoke all on function public.cancel_waiting_room(uuid) from public,anon; grant execute on function public.cancel_waiting_room(uuid) to authenticated;
revoke all on function public.play_move(uuid,int,int) from public,anon; grant execute on function public.play_move(uuid,int,int) to authenticated;
revoke all on function public.advance_timeout(uuid) from public,anon; grant execute on function public.advance_timeout(uuid) to authenticated;
revoke all on function public.resign_room(uuid) from public,anon; grant execute on function public.resign_room(uuid) to authenticated;
revoke all on function public.offer_draw(uuid) from public,anon; grant execute on function public.offer_draw(uuid) to authenticated;
revoke all on function public.answer_draw(uuid,boolean) from public,anon; grant execute on function public.answer_draw(uuid,boolean) to authenticated;
revoke all on function public.undo_move(uuid) from public,anon; grant execute on function public.undo_move(uuid) to authenticated;
revoke all on function public.admin_set_role(uuid,text) from public,anon; grant execute on function public.admin_set_role(uuid,text) to authenticated;

-- Realtime publication: chạy an toàn nếu bảng chưa có trong publication.
do $$ begin
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='rooms') then alter publication supabase_realtime add table public.rooms; end if;
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='moves') then alter publication supabase_realtime add table public.moves; end if;
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='profiles') then alter publication supabase_realtime add table public.profiles; end if;
end $$;

-- Storage avatar bucket. Public read, authenticated users may upload only under folder named by their uid.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('avatars','avatars',true,2097152,array['image/png','image/jpeg','image/webp','image/gif'])
on conflict(id) do update set public=true,file_size_limit=2097152,allowed_mime_types=array['image/png','image/jpeg','image/webp','image/gif'];
drop policy if exists "Avatar images are public" on storage.objects;
create policy "Avatar images are public" on storage.objects for select using (bucket_id='avatars');
drop policy if exists "Users upload own avatar" on storage.objects;
create policy "Users upload own avatar" on storage.objects for insert to authenticated with check (bucket_id='avatars' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists "Users update own avatar" on storage.objects;
create policy "Users update own avatar" on storage.objects for update to authenticated using (bucket_id='avatars' and (storage.foldername(name))[1]=auth.uid()::text) with check (bucket_id='avatars' and (storage.foldername(name))[1]=auth.uid()::text);
drop policy if exists "Users delete own avatar" on storage.objects;
create policy "Users delete own avatar" on storage.objects for delete to authenticated using (bucket_id='avatars' and (storage.foldername(name))[1]=auth.uid()::text);

-- Sau khi chạy script, đặt role admin thủ công bằng SQL (thay email):
-- update public.profiles set role='admin' where id=(select id from auth.users where email='your-admin@email.com');
