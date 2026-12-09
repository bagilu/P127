-- P127 V0.5 phase 1 candidate. Requires V0.4 p127_data schema.
-- Text-only submissions; no storage permissions changed. Do not apply to production before QA.
BEGIN;
CREATE TABLE p127_data."TblP127Submission" (
 "SubmissionID" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 "OwnerID" uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
 "PostID" uuid UNIQUE REFERENCES p127_data."TblP127Post"("PostID") ON DELETE RESTRICT,
 "Language" text NOT NULL CHECK ("Language" IN ('zh','en','ja')),
 "Title" text NOT NULL CHECK (length("Title") <= 240 AND length(btrim("Title")) >= 1),
 "Body" text NOT NULL CHECK (length("Body") <= 12000),
 "PlaceIDs" uuid[] NOT NULL DEFAULT '{}',
 "RecordDate" date,
 "State" text NOT NULL DEFAULT 'draft' CHECK ("State" IN ('draft','submitted','returned','approved')),
 "Revision" integer NOT NULL DEFAULT 1,
 "UpdatedAt" timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE p127_data."TblP127Review" (
 "ReviewID" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 "SubmissionID" uuid NOT NULL REFERENCES p127_data."TblP127Submission"("SubmissionID") ON DELETE CASCADE,
 "Revision" integer NOT NULL,
 "ReviewerID" uuid REFERENCES auth.users(id) ON DELETE SET NULL,
 "Decision" text NOT NULL CHECK ("Decision" IN ('approved','returned')),
 "Note" text NOT NULL DEFAULT '' CHECK(length("Note") <= 2000),
 "CreatedAt" timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON p127_data."TblP127Submission"("OwnerID","UpdatedAt");
CREATE INDEX ON p127_data."TblP127Submission"("State","UpdatedAt");
ALTER TABLE p127_data."TblP127Submission" ENABLE ROW LEVEL SECURITY;
ALTER TABLE p127_data."TblP127Review" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON p127_data."TblP127Submission",p127_data."TblP127Review" FROM PUBLIC,anon,authenticated;
-- No client table policies or grants: only explicitly authorized RPCs.
-- Japanese support for existing translations. Replace exact language CHECKs only.
DO $$
DECLARE r record; n integer;
BEGIN
 FOR r IN SELECT c.conname, c.conrelid::regclass AS tbl
 FROM pg_catalog.pg_constraint c
 WHERE c.contype='c' AND c.conrelid IN
 ('p127_data."TblP127PostTranslation"'::regclass,'p127_data."TblP127MediaTranslation"'::regclass)
 AND c.conkey=ARRAY[(SELECT a.attnum FROM pg_catalog.pg_attribute a WHERE a.attrelid=c.conrelid AND a.attname='Language')]::smallint[]
 LOOP
 EXECUTE format('ALTER TABLE %s DROP CONSTRAINT %I',r.tbl,r.conname);
 END LOOP;
 ALTER TABLE p127_data."TblP127PostTranslation" ADD CONSTRAINT "P127PostLanguageV05" CHECK ("Language" IN ('zh','en','ja'));
 ALTER TABLE p127_data."TblP127MediaTranslation" ADD CONSTRAINT "P127MediaLanguageV05" CHECK ("Language" IN ('zh','en','ja'));
END $$;
-- SECURITY DEFINER candidate exception: tables intentionally inaccessible to clients;
-- each RPC validates identity, ownership or editor membership, uses fixed search_path.
CREATE FUNCTION public."P127SaveSubmission"(p_id uuid,p_revision integer,p_language text,p_title text,p_body text,p_places uuid[],p_date date)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE u uuid:=auth.uid(); sid uuid; places uuid[]:=coalesce(p_places,'{}'::uuid[]);
BEGIN
 IF u IS NULL OR coalesce(auth.jwt()->>'is_anonymous','false')='true' THEN RAISE EXCEPTION 'P127: sign-in required'; END IF;
 IF cardinality(places)>4 OR EXISTS(SELECT 1 FROM unnest(places) x WHERE x IS NULL OR NOT EXISTS(SELECT 1 FROM p127_data."TblP127Place" p WHERE p."PlaceID"=x))
 OR cardinality(places)<>(SELECT count(DISTINCT x) FROM unnest(places) x) THEN RAISE EXCEPTION 'P127: invalid places'; END IF;
 IF p_id IS NULL THEN
 INSERT INTO p127_data."TblP127Submission"("OwnerID","Language","Title","Body","PlaceIDs","RecordDate")
 VALUES(u,p_language,p_title,p_body,places,p_date) RETURNING "SubmissionID" INTO sid;
 ELSE
 UPDATE p127_data."TblP127Submission" SET "Language"=p_language,"Title"=p_title,"Body"=p_body,"PlaceIDs"=places,"RecordDate"=p_date,
 "State"='draft',"Revision"="Revision"+1,"UpdatedAt"=now()
 WHERE "SubmissionID"=p_id AND "OwnerID"=u AND "Revision"=p_revision AND "State" IN ('draft','returned','approved')
 AND ("PostID" IS NULL OR "Language"=p_language)
 RETURNING "SubmissionID" INTO sid;
 IF sid IS NULL THEN RAISE EXCEPTION 'P127: unavailable or stale revision'; END IF;
 END IF;
 RETURN sid;
END $$;
CREATE FUNCTION public."P127MySubmissions"() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR coalesce(auth.jwt()->>'is_anonymous','false')='true' THEN RAISE EXCEPTION 'P127: sign-in required'; END IF;
 RETURN coalesce((SELECT jsonb_agg(to_jsonb(s)-'OwnerID' ORDER BY s."UpdatedAt" DESC) FROM p127_data."TblP127Submission" s WHERE s."OwnerID"=auth.uid()),'[]'::jsonb);
END $$;
CREATE FUNCTION public."P127SubmitSubmission"(p_id uuid,p_revision integer) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR coalesce(auth.jwt()->>'is_anonymous','false')='true' THEN RAISE EXCEPTION 'P127: sign-in required'; END IF;
 UPDATE p127_data."TblP127Submission" SET "State"='submitted',"UpdatedAt"=now()
 WHERE "SubmissionID"=p_id AND "OwnerID"=auth.uid() AND "Revision"=p_revision AND "State" IN ('draft','returned') AND length(btrim("Body"))>0;
 IF NOT FOUND THEN RAISE EXCEPTION 'P127: unavailable or stale revision'; END IF;
END $$;
CREATE FUNCTION public."P127ReviewQueue"() RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR coalesce(auth.jwt()->>'is_anonymous','false')='true' OR NOT public."P127IsEditor"() THEN RAISE EXCEPTION 'P127: editor required'; END IF;
 RETURN coalesce((SELECT jsonb_agg(to_jsonb(s)-'OwnerID' ORDER BY s."UpdatedAt") FROM p127_data."TblP127Submission" s WHERE s."State"='submitted'),'[]'::jsonb);
END $$;
CREATE FUNCTION public."P127ReviewSubmission"(p_id uuid,p_revision integer,p_decision text,p_note text DEFAULT '') RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE s p127_data."TblP127Submission"%ROWTYPE; pid uuid;
BEGIN
 IF auth.uid() IS NULL OR coalesce(auth.jwt()->>'is_anonymous','false')='true' OR NOT public."P127IsEditor"() THEN RAISE EXCEPTION 'P127: editor required'; END IF;
 IF p_decision IS NULL OR p_decision NOT IN ('approved','returned') THEN RAISE EXCEPTION 'P127: invalid decision'; END IF;
 SELECT * INTO s FROM p127_data."TblP127Submission" WHERE "SubmissionID"=p_id AND "State"='submitted' AND "Revision"=p_revision FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'P127: unavailable or stale revision'; END IF;
 IF p_decision='approved' THEN
 IF EXISTS(SELECT 1 FROM unnest(s."PlaceIDs") x WHERE NOT EXISTS(SELECT 1 FROM p127_data."TblP127Place" p WHERE p."PlaceID"=x)) THEN RAISE EXCEPTION 'P127: place no longer exists'; END IF;
 pid:=s."PostID";
 IF pid IS NULL THEN
 INSERT INTO p127_data."TblP127Post"("Slug","Category","Status","RecordDate","SortOrder")
 VALUES('reader-'||s."SubmissionID"::text,'journal','published',s."RecordDate",200) RETURNING "PostID" INTO pid;
 ELSE
 UPDATE p127_data."TblP127Post" SET "Status"='published',"RecordDate"=s."RecordDate","Revision"="Revision"+1,"UpdatedAt"=now()
 WHERE "PostID"=pid AND "Category"='journal';
 IF NOT FOUND THEN RAISE EXCEPTION 'P127: invalid publication target'; END IF;
 END IF;
 INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks")
 VALUES(pid,s."Language",s."Title",left(s."Body",240),true,jsonb_build_array(jsonb_build_object('type','paragraph','text',s."Body",'pairKey','reader-body')))
 ON CONFLICT ("PostID","Language") DO UPDATE SET "Title"=excluded."Title","Summary"=excluded."Summary","IsPublished"=true,"Blocks"=excluded."Blocks";
 -- Other language versions need review after the source is replaced.
 UPDATE p127_data."TblP127PostTranslation" SET "IsPublished"=false WHERE "PostID"=pid AND "Language"<>s."Language";
 DELETE FROM p127_data."TblP127PostPlace" WHERE "PostID"=pid;
 INSERT INTO p127_data."TblP127PostPlace"("PostID","PlaceID") SELECT pid,x FROM unnest(s."PlaceIDs") x;
 UPDATE p127_data."TblP127Submission" SET "PostID"=pid WHERE "SubmissionID"=p_id;
 END IF;
 INSERT INTO p127_data."TblP127Review"("SubmissionID","Revision","ReviewerID","Decision","Note") VALUES(p_id,p_revision,auth.uid(),p_decision,coalesce(p_note,''));
 UPDATE p127_data."TblP127Submission" SET "State"=p_decision,"UpdatedAt"=now() WHERE "SubmissionID"=p_id;
END $$;
REVOKE ALL ON FUNCTION public."P127SaveSubmission"(uuid,integer,text,text,text,uuid[],date) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public."P127SaveSubmission"(uuid,integer,text,text,text,uuid[],date) TO authenticated;
REVOKE ALL ON FUNCTION public."P127MySubmissions"() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public."P127MySubmissions"() TO authenticated;
REVOKE ALL ON FUNCTION public."P127SubmitSubmission"(uuid,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public."P127SubmitSubmission"(uuid,integer) TO authenticated;
REVOKE ALL ON FUNCTION public."P127ReviewQueue"() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public."P127ReviewQueue"() TO authenticated;
REVOKE ALL ON FUNCTION public."P127ReviewSubmission"(uuid,integer,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public."P127ReviewSubmission"(uuid,integer,text,text) TO authenticated;
CREATE FUNCTION public."P127MyReviewHistory"(p_id uuid) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR coalesce(auth.jwt()->>'is_anonymous','false')='true' THEN RAISE EXCEPTION 'P127: sign-in required'; END IF;
 IF NOT EXISTS(SELECT 1 FROM p127_data."TblP127Submission" s WHERE s."SubmissionID"=p_id AND s."OwnerID"=auth.uid()) THEN RAISE EXCEPTION 'P127: unavailable'; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('Revision',r."Revision",'Decision',r."Decision",'Note',r."Note",'CreatedAt',r."CreatedAt") ORDER BY r."CreatedAt",r."ReviewID") FROM p127_data."TblP127Review" r WHERE r."SubmissionID"=p_id),'[]'::jsonb);
END $$;
REVOKE ALL ON FUNCTION public."P127MyReviewHistory"(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public."P127MyReviewHistory"(uuid) TO authenticated;
COMMIT;
