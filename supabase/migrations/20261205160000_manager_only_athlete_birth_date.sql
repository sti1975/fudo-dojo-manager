-- Only the club manager may change an athlete's date of birth.
-- Linked athlete/parent accounts may still update weight, phone and email.
DO $migration$
DECLARE
  v_definition text;
  v_old text := 'if source_payload is null then raise exception ''Club data not found''; end if;';
  v_new text := 'if source_payload is null then raise exception ''Club data not found''; end if;

    if exists (
      select 1
      from jsonb_array_elements(coalesce(source_payload->''athletes'',''[]''::jsonb)) a
      where a->>''id'' = target_athlete_id
        and coalesce(a->>''birth'','''') <> coalesce(new_birth::text,'''')
    ) then
      raise exception ''Only the club manager can change an athlete birth date'';
    end if;';
BEGIN
  SELECT pg_get_functiondef('public.update_linked_athlete_profile(text,date,numeric,text,text)'::regprocedure)
    INTO v_definition;
  IF position(v_old in v_definition) = 0 THEN
    RAISE EXCEPTION 'Could not locate expected update_linked_athlete_profile insertion point';
  END IF;
  v_definition := replace(v_definition, v_old, v_new);
  EXECUTE v_definition;
END
$migration$;
