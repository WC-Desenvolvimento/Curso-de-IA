create schema if not exists curso;
revoke all on schema curso from public, anon, authenticated;
create table curso.config (id boolean primary key default true check (id), dono uuid not null references auth.users(id), chave text);
create table curso.alunos (email text primary key check (email = lower(btrim(email)) and position('@' in email) > 1), nome text not null, telefone text not null default '', compra date not null, expira date not null, origem text not null default 'manual', status text not null default 'ativo' check (status in ('ativo','bloqueado')), senha text, criado timestamptz not null default now(), ultimo_acesso timestamptz);
create table curso.sessoes (hash text primary key, email text not null references curso.alunos(email) on delete cascade, ate timestamptz not null);
create index on curso.sessoes (email);
create table curso.tentativas (email text not null, em timestamptz not null default now());
create index on curso.tentativas (email, em);
alter table curso.config enable row level security;
alter table curso.alunos enable row level security;
alter table curso.sessoes enable row level security;
alter table curso.tentativas enable row level security;
insert into curso.config (dono) select owner from public.app_dados where app = 'wcvendas';

create function curso.hoje() returns date language sql stable set search_path = '' as $$ select (now() at time zone 'America/Sao_Paulo')::date $$;
create function curso.resumo(t text) returns text language sql immutable set search_path = '' as $$ select encode(extensions.digest(t, 'sha256'), 'hex') $$;
create function curso.so_dono() returns void language plpgsql stable set search_path = '' as $$
begin if auth.uid() is null or not exists (select 1 from curso.config c where c.dono = auth.uid()) then raise exception 'Sem permissão' using errcode = '42501'; end if; end $$;
create function curso.falhou(e text) returns jsonb language plpgsql set search_path = '' as $$
begin insert into curso.tentativas (email) values (e); return jsonb_build_object('erro', 'senha'); end $$;
create function curso.travado(e text) returns boolean language plpgsql set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtext('curso:' || e));
  delete from curso.tentativas where em < now() - interval '15 minutes';
  return (select count(*) >= 8 from curso.tentativas where email = e);
end $$;
create function curso.situacao(a curso.alunos) returns jsonb language sql stable set search_path = '' as $$
  select case when a.status = 'bloqueado' then jsonb_build_object('erro', 'bloqueado') when a.expira < curso.hoje() then jsonb_build_object('erro', 'vencido', 'expira', a.expira) end $$;
create function curso.dados(a curso.alunos) returns jsonb language sql stable set search_path = '' as $$
  select jsonb_build_object('email', a.email, 'nome', a.nome, 'expira', a.expira, 'chave', (select c.chave from curso.config c)) $$;
create function curso.abrir(a curso.alunos, lembrar boolean) returns jsonb language plpgsql set search_path = '' as $$
declare t text := encode(extensions.gen_random_bytes(32), 'hex'); s jsonb := curso.situacao(a);
begin
  if s is not null then return s; end if;
  delete from curso.tentativas where email = a.email;
  delete from curso.sessoes where ate < now();
  insert into curso.sessoes values (curso.resumo(t), a.email, now() + case when lembrar then interval '60 days' else interval '1 day' end);
  update curso.alunos set ultimo_acesso = now() where email = a.email;
  return curso.dados(a) || jsonb_build_object('sessao', t);
end $$;

create function public.curso_entrar(p_email text, p_senha text, p_lembrar boolean default true) returns jsonb language plpgsql security definer set search_path = '' as $$
declare e text := left(lower(btrim(p_email)), 200); a curso.alunos; ok boolean;
begin
  if (select chave is null from curso.config) then return jsonb_build_object('erro', 'preparando'); end if;
  if curso.travado(e) then return jsonb_build_object('erro', 'muitas'); end if;
  select * into a from curso.alunos where email = e;
  ok := extensions.crypt(left(p_senha, 72), coalesce(a.senha, extensions.gen_salt('bf', 10))) = a.senha;
  if ok is not true then return curso.falhou(e); end if;
  return curso.abrir(a, p_lembrar);
end $$;
create function public.curso_adotar(p_email text, p_senha text, p_prova text, p_lembrar boolean default true) returns jsonb language plpgsql security definer set search_path = '' as $$
declare e text := left(lower(btrim(p_email)), 200); a curso.alunos;
begin
  if curso.travado(e) then return jsonb_build_object('erro', 'muitas'); end if;
  select * into a from curso.alunos where email = e and senha is null;
  if a.email is null or p_prova is distinct from (select chave from curso.config) or length(p_senha) < 6 then return curso.falhou(e); end if;
  update curso.alunos set senha = extensions.crypt(left(p_senha, 72), extensions.gen_salt('bf', 10)) where email = e;
  return curso.abrir(a, p_lembrar);
end $$;
create function public.curso_sessao(p_sessao text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare a curso.alunos;
begin
  select x.* into a from curso.sessoes s join curso.alunos x on x.email = s.email where s.hash = curso.resumo(p_sessao) and s.ate > now();
  if a.email is null then return jsonb_build_object('erro', 'sessao'); end if;
  return coalesce(curso.situacao(a), curso.dados(a));
end $$;
create function public.curso_sair(p_sessao text) returns void language sql security definer set search_path = '' as $$ delete from curso.sessoes where hash = curso.resumo(p_sessao) $$;
create function public.curso_trocar_senha(p_sessao text, p_atual text, p_nova text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare a curso.alunos;
begin
  select x.* into a from curso.sessoes s join curso.alunos x on x.email = s.email where s.hash = curso.resumo(p_sessao) and s.ate > now();
  if a.email is null then return jsonb_build_object('erro', 'sessao'); end if;
  if curso.travado(a.email) then return jsonb_build_object('erro', 'muitas'); end if;
  if extensions.crypt(left(p_atual, 72), a.senha) is distinct from a.senha then return curso.falhou(a.email); end if;
  if length(p_nova) < 8 then return jsonb_build_object('erro', 'curta'); end if;
  update curso.alunos set senha = extensions.crypt(left(p_nova, 72), extensions.gen_salt('bf', 10)) where email = a.email;
  delete from curso.sessoes where email = a.email and hash <> curso.resumo(p_sessao);
  return jsonb_build_object('ok', true);
end $$;

create function public.curso_admin_dados() returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  perform curso.so_dono();
  return jsonb_build_object('pronto', (select chave is not null from curso.config), 'alunos', coalesce((select jsonb_agg((to_jsonb(a) - 'senha' - 'criado') || jsonb_build_object('tem_senha', a.senha is not null)) from curso.alunos a), '[]'::jsonb));
end $$;
create function public.curso_admin_gravar(p_alunos jsonb) returns integer language plpgsql security definer set search_path = '' as $$
declare j jsonb; e text; n integer := 0; h text;
begin
  perform curso.so_dono();
  for j in select * from jsonb_array_elements(p_alunos) loop
    e := lower(btrim(j->>'email'));
    h := case when length(j->>'senha') >= 8 then extensions.crypt(left(j->>'senha', 72), extensions.gen_salt('bf', 10)) end;
    insert into curso.alunos as t (email, nome, telefone, compra, expira, origem, status, senha)
    values (e, coalesce(nullif(btrim(j->>'nome'), ''), e), coalesce(j->>'telefone', ''), coalesce((j->>'compra')::date, curso.hoje()), (j->>'expira')::date, coalesce(j->>'origem', 'manual'), coalesce(j->>'status', 'ativo'), h)
    on conflict (email) do update set nome = excluded.nome, telefone = excluded.telefone, compra = excluded.compra, expira = excluded.expira, origem = excluded.origem, status = excluded.status, senha = coalesce(h, t.senha);
    if h is not null or j->>'status' = 'bloqueado' then delete from curso.sessoes where email = e; end if;
    if h is not null then delete from curso.tentativas where email = e; end if;
    n := n + 1;
  end loop;
  return n;
end $$;
create function public.curso_admin_excluir(p_email text) returns void language plpgsql security definer set search_path = '' as $$
begin perform curso.so_dono(); delete from curso.alunos where email = lower(btrim(p_email)); end $$;
create function public.curso_admin_trazer(p_chave text, p_alunos jsonb) returns integer language plpgsql security definer set search_path = '' as $$
declare n integer;
begin
  perform curso.so_dono();
  if length(p_chave) <> 44 then raise exception 'Chave inválida'; end if;
  if exists (select 1 from curso.config where chave is not null) then raise exception 'Os alunos já foram trazidos'; end if;
  n := public.curso_admin_gravar(p_alunos);
  update curso.config set chave = p_chave where id;
  return n;
end $$;

revoke all on all functions in schema curso from public, anon, authenticated;
revoke all on function public.curso_entrar(text,text,boolean), public.curso_adotar(text,text,text,boolean), public.curso_sessao(text), public.curso_sair(text), public.curso_trocar_senha(text,text,text), public.curso_admin_dados(), public.curso_admin_gravar(jsonb), public.curso_admin_excluir(text), public.curso_admin_trazer(text,jsonb) from public, anon, authenticated;
grant execute on function public.curso_entrar(text,text,boolean), public.curso_adotar(text,text,text,boolean), public.curso_sessao(text), public.curso_sair(text), public.curso_trocar_senha(text,text,text) to anon, authenticated;
grant execute on function public.curso_admin_dados(), public.curso_admin_gravar(jsonb), public.curso_admin_excluir(text), public.curso_admin_trazer(text,jsonb) to authenticated;
