-- Adds USDC on Ethereum (ERC20) to the admin swap feature, as asset id USDC_ETH.
-- Runs after 20261208120000_swap_usdc_base.sql. ChangeNOW names it ticker 'usdc' on network 'eth'.
-- Keep the asset ids in sync with SwapAsset in novaroom-admin/src/api.ts.

create or replace function public.swap_asset_ticker(asset text)
 returns text
 language sql
 immutable
as $function$
  select case asset
    when 'TAO' then 'tao'
    when 'USDT_BSC' then 'usdt'
    when 'USDT_ETH' then 'usdt'
    when 'USDC_BASE' then 'usdc'
    when 'USDC_ETH' then 'usdc'
  end;
$function$;

create or replace function public.swap_asset_network(asset text)
 returns text
 language sql
 immutable
as $function$
  select case asset
    when 'TAO' then 'tao'
    when 'USDT_BSC' then 'bsc'
    when 'USDT_ETH' then 'eth'
    when 'USDC_BASE' then 'base'
    when 'USDC_ETH' then 'eth'
  end;
$function$;

create or replace function public.swap_address_ok(asset text, address text)
 returns boolean
 language sql
 immutable
as $function$
  select case
    when asset in ('USDT_BSC', 'USDT_ETH', 'USDC_BASE', 'USDC_ETH') then address ~ '^0x[0-9a-fA-F]{40}$'
    when asset = 'TAO' then address ~ '^5[1-9A-HJ-NP-Za-km-z]{47}$'
    else false
  end;
$function$;

create or replace function public.swap_asset_label(asset text)
 returns text
 language sql
 immutable
as $function$
  select case asset
    when 'USDT_BSC' then 'USDT (BSC)'
    when 'USDT_ETH' then 'USDT (ERC20)'
    when 'USDC_BASE' then 'USDC (Base)'
    when 'USDC_ETH' then 'USDC (ERC20)'
    else asset
  end;
$function$;

create or replace function public.swap_asset_chain(asset text)
 returns text
 language sql
 immutable
as $function$
  select case asset
    when 'TAO' then 'TAO (Bittensor)'
    when 'USDT_BSC' then 'BNB Smart Chain'
    when 'USDT_ETH' then 'Ethereum'
    when 'USDC_BASE' then 'Base'
    when 'USDC_ETH' then 'Ethereum'
  end;
$function$;

alter table public.crypto_swaps drop constraint if exists crypto_swaps_assets;
alter table public.crypto_swaps add constraint crypto_swaps_assets check (
  from_asset = any (array['TAO', 'USDT_BSC', 'USDT_ETH', 'USDC_BASE', 'USDC_ETH'])
  and to_asset = any (array['TAO', 'USDT_BSC', 'USDT_ETH', 'USDC_BASE', 'USDC_ETH'])
  and from_asset <> to_asset
);
