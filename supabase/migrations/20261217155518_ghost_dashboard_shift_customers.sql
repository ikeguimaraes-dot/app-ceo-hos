-- Revenue and tips keep their existing hourly or period source.
-- For hourly splits, use complete hourly counts first, then a matching Lorean period.
do $migration$
declare
  definition text := pg_get_functiondef('ghost_private.dashboard_full_v2(uuid,date)'::regprocedure);
  change record;
begin
  for change in
    select * from (values
      (
        $before$sum(coalesce(h.consumo,0)) consumption,sum(coalesce(h.gorjeta,0)) tips
    from public.lorean_horarios h join workdays w on w.id=h.workday_id_fk
    where coalesce(h.consumo,0)>0 and h.hora between 0 and 23 group by h.workday_id_fk,shift_name$before$,
        $after$sum(h.consumo) filter(where h.consumo>0) consumption,
      sum(coalesce(h.gorjeta,0)) filter(where h.consumo>0) tips,
      case when count(h.clientes)=count(*) and min(h.clientes)>=0
        then sum(h.clientes)::numeric end customers
    from public.lorean_horarios h join workdays w on w.id=h.workday_id_fk
    where h.hora between 0 and 23 and (h.consumo>0 or h.clientes is not null)
    group by h.workday_id_fk,shift_name having bool_or(h.consumo>0)$after$
      ),
      (
        $before$case when count(t.clientes)=count(*) then sum(t.clientes)::numeric else null end customers$before$,
        $after$case when count(t.clientes)=count(*) and min(t.clientes)>=0
        then sum(t.clientes)::numeric end customers$after$
      ),
      (
        $before$select h.workday_id_fk,h.shift_name,h.consumption,h.tips,null::numeric customers,true derived
    from horario_classified h join horario_valid v using(workday_id_fk)$before$,
        $after$select h.workday_id_fk,h.shift_name,h.consumption,h.tips,
      coalesce(h.customers,t.customers) customers,true derived
    from horario_classified h join horario_valid v using(workday_id_fk)
    left join turno_valid valid_period using(workday_id_fk)
    left join turno_classified t on t.workday_id_fk=valid_period.workday_id_fk
      and t.shift_name=h.shift_name and t.consumption=h.consumption$after$
      )
    ) changes(before_text,after_text)
  loop
    if cardinality(string_to_array(definition,change.before_text))<>2 then
      raise exception 'dashboard_shift_customers_definition_changed';
    end if;
    definition:=replace(definition,change.before_text,change.after_text);
  end loop;

  execute definition;
end $migration$;
