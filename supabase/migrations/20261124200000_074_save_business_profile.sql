BEGIN;

CREATE FUNCTION public.save_business_profile(
  p_business_id uuid,
  p_profile jsonb,
  p_legal_name text DEFAULT NULL,
  p_commerce jsonb DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = pg_catalog, public
AS $function$
DECLARE
  v_actor_id uuid := auth.uid();
  v_legal_name text;
  v_profile public.business_profile_settings%ROWTYPE;
  v_commerce public.business_commerce_profiles%ROWTYPE;
  v_profile_fields constant text[] := ARRAY[
    'display_name', 'business_type', 'registered_country', 'primary_currency',
    'default_language', 'timezone', 'email', 'phone', 'website',
    'street_address', 'city', 'postal_code'
  ];
  v_commerce_fields constant text[] := ARRAY['gst_registered', 'gstin', 'tax_system'];
BEGIN
  IF v_actor_id IS NULL OR p_business_id IS NULL
      OR NOT coalesce(public.has_business_permission(p_business_id, 'settings.manage'), false) THEN
    RAISE EXCEPTION 'Business profile changes are not permitted.' USING ERRCODE = '42501';
  END IF;

  IF jsonb_typeof(p_profile) IS DISTINCT FROM 'object'
      OR NOT (p_profile ?& v_profile_fields)
      OR (p_profile - v_profile_fields) <> '{}'::jsonb
      OR EXISTS (SELECT 1 FROM jsonb_each(p_profile) AS field
                 WHERE jsonb_typeof(field.value) <> 'string')
      OR btrim(p_profile->>'display_name') = '' THEN
    RAISE EXCEPTION 'Invalid business profile fields.' USING ERRCODE = '22023';
  END IF;

  IF p_commerce IS NOT NULL THEN
    IF jsonb_typeof(p_commerce) IS DISTINCT FROM 'object'
        OR NOT (p_commerce ?& v_commerce_fields)
        OR (p_commerce - v_commerce_fields) <> '{}'::jsonb
        OR jsonb_typeof(p_commerce->'gst_registered') IS DISTINCT FROM 'boolean'
        OR jsonb_typeof(p_commerce->'tax_system') IS DISTINCT FROM 'string'
        OR (p_commerce->'gst_registered' = 'true'::jsonb AND (
          jsonb_typeof(p_commerce->'gstin') IS DISTINCT FROM 'string'
          OR btrim(p_commerce->>'gstin') = ''
        ))
        OR (p_commerce->'gst_registered' = 'false'::jsonb
            AND p_commerce->'gstin' IS DISTINCT FROM 'null'::jsonb) THEN
      RAISE EXCEPTION 'Invalid tax fields.' USING ERRCODE = '22023';
    END IF;
  END IF;

  IF p_legal_name IS NOT NULL THEN
    p_legal_name := btrim(p_legal_name);
    IF p_legal_name = '' THEN
      RAISE EXCEPTION 'Legal entity name is required.' USING ERRCODE = '22023';
    END IF;

    UPDATE public.businesses
    SET legal_name = p_legal_name, updated_at = now()
    WHERE id = p_business_id AND owner_user_id = v_actor_id
    RETURNING legal_name INTO v_legal_name;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Only the business owner can change the legal entity name.' USING ERRCODE = '42501';
    END IF;
  ELSE
    SELECT legal_name INTO v_legal_name FROM public.businesses WHERE id = p_business_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Business profile changes are not permitted.' USING ERRCODE = '42501';
    END IF;
  END IF;

  INSERT INTO public.business_profile_settings AS profile (
    business_id, legal_entity_name, display_name, business_type, registered_country,
    primary_currency, default_language, timezone, email, phone, website,
    street_address, city, postal_code
  ) VALUES (
    p_business_id, v_legal_name, p_profile->>'display_name', p_profile->>'business_type',
    p_profile->>'registered_country', p_profile->>'primary_currency',
    p_profile->>'default_language', p_profile->>'timezone', p_profile->>'email',
    p_profile->>'phone', p_profile->>'website', p_profile->>'street_address',
    p_profile->>'city', p_profile->>'postal_code'
  ) ON CONFLICT (business_id) DO UPDATE SET
    legal_entity_name = CASE WHEN p_legal_name IS NULL THEN profile.legal_entity_name
                             ELSE EXCLUDED.legal_entity_name END,
    display_name = EXCLUDED.display_name,
    business_type = EXCLUDED.business_type,
    registered_country = EXCLUDED.registered_country,
    primary_currency = EXCLUDED.primary_currency,
    default_language = EXCLUDED.default_language,
    timezone = EXCLUDED.timezone,
    email = EXCLUDED.email,
    phone = EXCLUDED.phone,
    website = EXCLUDED.website,
    street_address = EXCLUDED.street_address,
    city = EXCLUDED.city,
    postal_code = EXCLUDED.postal_code
  RETURNING * INTO v_profile;

  IF p_commerce IS NOT NULL THEN
    UPDATE public.business_commerce_profiles
    SET gst_registered = (p_commerce->>'gst_registered')::boolean,
        gstin = p_commerce->>'gstin',
        tax_system = p_commerce->>'tax_system'
    WHERE business_id = p_business_id
    RETURNING * INTO v_commerce;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Complete commerce setup before changing tax settings.' USING ERRCODE = 'P0002';
    END IF;
  END IF;

  IF (to_jsonb(v_profile) @> p_profile) IS DISTINCT FROM true
      OR (p_legal_name IS NOT NULL AND (
        v_legal_name IS DISTINCT FROM p_legal_name
        OR v_profile.legal_entity_name IS DISTINCT FROM p_legal_name
      ))
      OR (p_commerce IS NOT NULL AND (to_jsonb(v_commerce) @> p_commerce) IS DISTINCT FROM true) THEN
    RAISE EXCEPTION 'Business profile changes could not be confirmed.';
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'business_id', p_business_id,
    'legal_name', v_legal_name,
    'profile', to_jsonb(v_profile),
    'commerce', CASE WHEN p_commerce IS NOT NULL THEN jsonb_build_object(
      'gst_registered', v_commerce.gst_registered,
      'gstin', v_commerce.gstin,
      'tax_system', v_commerce.tax_system
    ) END
  );
END;
$function$;

REVOKE EXECUTE ON FUNCTION public.save_business_profile(uuid, jsonb, text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.save_business_profile(uuid, jsonb, text, jsonb) TO authenticated;

COMMIT;
