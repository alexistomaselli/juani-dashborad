-- Choosing a physical prize is separate from handing it to the customer.
CREATE OR REPLACE FUNCTION public.promo_assign_prize(p_participant uuid, p_prize uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE p public."PromoParticipant"; prize public."PromoPrize"; goal integer;
BEGIN
  IF NOT public.juani_promo_admin() THEN RAISE EXCEPTION 'Acceso denegado'; END IF;
  SELECT * INTO STRICT p FROM public."PromoParticipant" WHERE id = p_participant;
  PERFORM 1 FROM public."PromoCampaign" WHERE id = p.campaign_id FOR UPDATE;
  SELECT * INTO STRICT p FROM public."PromoParticipant" WHERE id = p_participant FOR UPDATE;
  SELECT * INTO STRICT prize FROM public."PromoPrize" WHERE id = p_prize FOR UPDATE;
  SELECT target INTO STRICT goal FROM public."PromoCampaign" WHERE id = p.campaign_id;
  IF NOT p.participating OR p.benefit IS DISTINCT FROM 'PRIZE'
     OR p.benefit_status IS DISTINCT FROM 'PENDING' OR p.confirmed < goal THEN
    RAISE EXCEPTION 'El cliente no tiene un premio asegurado pendiente.';
  END IF;
  IF prize.campaign_id <> p.campaign_id OR prize.delivered_at IS NOT NULL THEN
    RAISE EXCEPTION 'El premio no está disponible en esta promoción.';
  END IF;
  IF prize.participant_id = p.id THEN RETURN; END IF;
  IF prize.participant_id IS NOT NULL THEN RAISE EXCEPTION 'Este premio ya está reservado.'; END IF;
  IF EXISTS (SELECT 1 FROM public."PromoPrize" WHERE participant_id = p.id) THEN
    RAISE EXCEPTION 'El cliente ya eligió otro premio.';
  END IF;
  UPDATE public."PromoPrize" SET participant_id = p.id WHERE id = p_prize;
  INSERT INTO public."PromoEvent"(campaign_id, participant_id, event, details)
  VALUES (p.campaign_id, p.id, 'PRIZE_ASSIGNED', jsonb_build_object('prize_id', p_prize, 'prize_name', prize.name));
END $$;

CREATE OR REPLACE FUNCTION public.promo_unassign_prize(p_prize uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE prize public."PromoPrize";
BEGIN
  IF NOT public.juani_promo_admin() THEN RAISE EXCEPTION 'Acceso denegado'; END IF;
  SELECT * INTO STRICT prize FROM public."PromoPrize" WHERE id = p_prize;
  PERFORM 1 FROM public."PromoCampaign" WHERE id = prize.campaign_id FOR UPDATE;
  SELECT * INTO STRICT prize FROM public."PromoPrize" WHERE id = p_prize FOR UPDATE;
  IF prize.delivered_at IS NOT NULL THEN RAISE EXCEPTION 'Un premio entregado no se puede desasignar.'; END IF;
  IF prize.participant_id IS NULL THEN RETURN; END IF;
  UPDATE public."PromoPrize" SET participant_id = NULL WHERE id = p_prize;
  INSERT INTO public."PromoEvent"(campaign_id, participant_id, event, details)
  VALUES (prize.campaign_id, prize.participant_id, 'PRIZE_UNASSIGNED', jsonb_build_object('prize_id', p_prize, 'prize_name', prize.name));
END $$;

CREATE OR REPLACE FUNCTION public.promo_deliver_prize(p_participant uuid, p_prize uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE p public."PromoParticipant"; prize public."PromoPrize"; goal integer;
BEGIN
  IF NOT public.juani_promo_admin() THEN RAISE EXCEPTION 'Acceso denegado'; END IF;
  SELECT * INTO STRICT p FROM public."PromoParticipant" WHERE id = p_participant;
  PERFORM 1 FROM public."PromoCampaign" WHERE id = p.campaign_id FOR UPDATE;
  SELECT * INTO STRICT p FROM public."PromoParticipant" WHERE id = p_participant FOR UPDATE;
  SELECT * INTO STRICT prize FROM public."PromoPrize" WHERE id = p_prize FOR UPDATE;
  IF NOT p.participating OR p.benefit IS DISTINCT FROM 'PRIZE'
     OR p.benefit_status IS DISTINCT FROM 'PENDING' THEN
    RAISE EXCEPTION 'El cliente no tiene un premio pendiente.';
  END IF;
  SELECT target INTO STRICT goal FROM public."PromoCampaign" WHERE id = p.campaign_id;
  IF p.confirmed < goal THEN
    RAISE EXCEPTION 'Primero deben entregarse los pedidos que completan las porciones.';
  END IF;
  IF prize.campaign_id <> p.campaign_id OR prize.delivered_at IS NOT NULL
     OR (prize.participant_id IS NOT NULL AND prize.participant_id <> p.id) THEN
    RAISE EXCEPTION 'Ese premio ya fue elegido o entregado a otra persona.';
  END IF;
  IF EXISTS (SELECT 1 FROM public."PromoPrize" WHERE participant_id = p.id AND id <> p_prize) THEN
    RAISE EXCEPTION 'El cliente ya eligió otro premio.';
  END IF;
  UPDATE public."PromoPrize" SET participant_id = p.id, delivered_at = clock_timestamp() WHERE id = p_prize;
  UPDATE public."PromoParticipant" SET benefit_status = 'USED', used_at = clock_timestamp() WHERE id = p.id;
  INSERT INTO public."PromoEvent"(campaign_id, participant_id, event, details)
  VALUES (p.campaign_id, p.id, 'PRIZE_DELIVERED', jsonb_build_object('prize_id', p_prize, 'prize_name', prize.name));
END $$;

REVOKE ALL ON FUNCTION public.promo_assign_prize(uuid, uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.promo_unassign_prize(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.promo_assign_prize(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.promo_unassign_prize(uuid) TO authenticated;
