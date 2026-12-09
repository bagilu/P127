-- Candidate, staging only. Run after 11. No changes to other buckets.
BEGIN;
CREATE TABLE p127_data."TblP127SubmissionPhoto"(
 "PhotoID" uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 "SubmissionID" uuid NOT NULL REFERENCES p127_data."TblP127Submission"("SubmissionID") ON DELETE CASCADE,
 "Path" text NOT NULL UNIQUE,
 "MimeType" text NOT NULL CHECK("MimeType" IN ('image/jpeg','image/png','image/webp')),
 "Caption" text NOT NULL DEFAULT '' CHECK(length("Caption")<=500),
 "SortOrder" integer NOT NULL DEFAULT 0,
 "Active" boolean NOT NULL DEFAULT true
);
CREATE INDEX ON p127_data."TblP127SubmissionPhoto"("SubmissionID");
ALTER TABLE p127_data."TblP127SubmissionPhoto" ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON p127_data."TblP127SubmissionPhoto" FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public."P127ReaderPhotoUploadable"(p_path text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT auth.uid() IS NOT NULL AND coalesce(auth.jwt()->>'is_anonymous','false')<>'true' AND EXISTS(
 SELECT 1 FROM p127_data."TblP127SubmissionPhoto" ph JOIN p127_data."TblP127Submission" s USING("SubmissionID")
 WHERE ph."Path"=p_path AND ph."Active" AND s."OwnerID"=auth.uid() AND s."State" IN ('draft','returned'));
$$;
CREATE OR REPLACE FUNCTION public."P127MediaReadable"(p_path text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT public."P127IsEditor"() OR EXISTS (
 SELECT 1 FROM p127_data."TblP127Media" m JOIN p127_data."TblP127Post" p USING("PostID")
 JOIN p127_data."TblP127PostTranslation" t USING("PostID")
 WHERE m."Path"=p_path AND p."Status"='published' AND t."IsPublished"
 AND EXISTS(SELECT 1 FROM jsonb_array_elements(t."Blocks") b WHERE b->>'mediaId'=m."MediaID"::text))
 OR EXISTS(SELECT 1 FROM p127_data."TblP127SubmissionPhoto" ph JOIN p127_data."TblP127Submission" s USING("SubmissionID")
 WHERE ph."Path"=p_path AND s."OwnerID"=auth.uid());
$$;
CREATE FUNCTION public."P127RegisterReaderPhoto"(p_id uuid,p_revision integer,p_mime text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE pid uuid:=gen_random_uuid(); path text; rev integer;
BEGIN
 IF auth.uid() IS NULL OR coalesce(auth.jwt()->>'is_anonymous','false')='true' THEN RAISE EXCEPTION 'P127: sign-in required'; END IF;
 IF p_mime IS NULL OR p_mime NOT IN ('image/jpeg','image/png','image/webp') THEN RAISE EXCEPTION 'P127: invalid photo format'; END IF;
 UPDATE p127_data."TblP127Submission" SET "Revision"="Revision"+1,"UpdatedAt"=now()
 WHERE "SubmissionID"=p_id AND "OwnerID"=auth.uid() AND "Revision"=p_revision AND "State" IN ('draft','returned') RETURNING "Revision" INTO rev;
 IF rev IS NULL THEN RAISE EXCEPTION 'P127: unavailable or stale revision'; END IF;
 IF (SELECT count(*) FROM p127_data."TblP127SubmissionPhoto" WHERE "SubmissionID"=p_id AND "Active")>=8 OR (SELECT count(*) FROM p127_data."TblP127SubmissionPhoto" WHERE "SubmissionID"=p_id)>=24 THEN RAISE EXCEPTION 'P127: photo quota reached'; END IF;
 path:='reader/'||p_id::text||'/'||pid::text||CASE p_mime WHEN 'image/jpeg' THEN '.jpg' WHEN 'image/png' THEN '.png' ELSE '.webp' END;
 INSERT INTO p127_data."TblP127SubmissionPhoto"("PhotoID","SubmissionID","Path","MimeType","SortOrder") VALUES(pid,p_id,path,p_mime,rev);
 RETURN jsonb_build_object('PhotoID',pid,'Path',path,'Revision',rev);
END $$;
CREATE FUNCTION public."P127ReaderPhotos"(p_id uuid) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR coalesce(auth.jwt()->>'is_anonymous','false')='true' OR NOT EXISTS(SELECT 1 FROM p127_data."TblP127Submission" s WHERE s."SubmissionID"=p_id AND (s."OwnerID"=auth.uid() OR (public."P127IsEditor"() AND s."State"='submitted'))) THEN RAISE EXCEPTION 'P127: unavailable'; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('PhotoID',ph."PhotoID",'Path',ph."Path",'Caption',ph."Caption",'SortOrder',ph."SortOrder",'Uploaded',EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id='p127-media' AND o.name=ph."Path")) ORDER BY ph."SortOrder",ph."PhotoID") FROM p127_data."TblP127SubmissionPhoto" ph WHERE ph."SubmissionID"=p_id AND ph."Active"),'[]'::jsonb);
END $$;
CREATE FUNCTION public."P127EditReaderPhoto"(p_id uuid,p_revision integer,p_photo uuid,p_caption text,p_order integer,p_remove boolean) RETURNS integer LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE rev integer;
BEGIN
 IF auth.uid() IS NULL OR coalesce(auth.jwt()->>'is_anonymous','false')='true' THEN RAISE EXCEPTION 'P127: sign-in required'; END IF;
 UPDATE p127_data."TblP127Submission" SET "Revision"="Revision"+1,"UpdatedAt"=now() WHERE "SubmissionID"=p_id AND "OwnerID"=auth.uid() AND "Revision"=p_revision AND "State" IN ('draft','returned') RETURNING "Revision" INTO rev;
 IF rev IS NULL THEN RAISE EXCEPTION 'P127: unavailable or stale revision'; END IF;
 UPDATE p127_data."TblP127SubmissionPhoto" SET "Caption"=coalesce(p_caption,''),"SortOrder"=p_order,"Active"=NOT coalesce(p_remove,false)
 WHERE "SubmissionID"=p_id AND "PhotoID"=p_photo AND "Active";
 IF NOT FOUND THEN RAISE EXCEPTION 'P127: unavailable photo'; END IF;
 RETURN rev;
END $$;
-- Dedicated reader namespace: immutable uploads, no overwrite or client deletion.
DROP POLICY IF EXISTS "P127 media insert" ON storage.objects;
CREATE POLICY "P127 media insert" ON storage.objects FOR INSERT TO authenticated WITH CHECK(bucket_id='p127-media' AND ((name NOT LIKE 'reader/%' AND public."P127IsEditor"()) OR public."P127ReaderPhotoUploadable"(name)));
DROP POLICY IF EXISTS "P127 guard insert" ON storage.objects;
CREATE POLICY "P127 guard insert" ON storage.objects AS RESTRICTIVE FOR INSERT TO anon,authenticated WITH CHECK(bucket_id<>'p127-media' OR ((name NOT LIKE 'reader/%' AND public."P127IsEditor"()) OR public."P127ReaderPhotoUploadable"(name)));
DROP POLICY IF EXISTS "P127 guard delete" ON storage.objects;
CREATE POLICY "P127 guard delete" ON storage.objects AS RESTRICTIVE FOR DELETE TO anon,authenticated USING(bucket_id<>'p127-media' OR (name NOT LIKE 'reader/%' AND public."P127IsEditor"()));
DROP POLICY IF EXISTS "P127 guard update" ON storage.objects;
CREATE POLICY "P127 guard update" ON storage.objects AS RESTRICTIVE FOR UPDATE TO anon,authenticated USING(bucket_id<>'p127-media') WITH CHECK(bucket_id<>'p127-media');
CREATE OR REPLACE FUNCTION public."P127SubmitSubmission"(p_id uuid,p_revision integer) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR coalesce(auth.jwt()->>'is_anonymous','false')='true' THEN RAISE EXCEPTION 'P127: sign-in required'; END IF;
 UPDATE p127_data."TblP127Submission" SET "State"='submitted',"UpdatedAt"=now()
 WHERE "SubmissionID"=p_id AND "OwnerID"=auth.uid() AND "Revision"=p_revision AND "State" IN ('draft','returned') AND length(btrim("Body"))>0;
 IF NOT FOUND THEN RAISE EXCEPTION 'P127: unavailable or stale revision'; END IF;
 IF EXISTS(SELECT 1 FROM p127_data."TblP127SubmissionPhoto" ph WHERE ph."SubmissionID"=p_id AND ph."Active" AND NOT EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id='p127-media' AND o.name=ph."Path")) THEN RAISE EXCEPTION 'P127: photo upload incomplete'; END IF;
END $$;
CREATE OR REPLACE FUNCTION public."P127ReviewSubmission"(p_id uuid,p_revision integer,p_decision text,p_note text DEFAULT '') RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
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
 IF EXISTS(SELECT 1 FROM p127_data."TblP127SubmissionPhoto" ph WHERE ph."SubmissionID"=p_id AND ph."Active" AND NOT EXISTS(SELECT 1 FROM storage.objects o WHERE o.bucket_id='p127-media' AND o.name=ph."Path")) THEN RAISE EXCEPTION 'P127: photo upload incomplete'; END IF;
 INSERT INTO p127_data."TblP127Media"("MediaID","PostID","Path","MimeType","OriginalName")
 SELECT ph."PhotoID",pid,ph."Path",ph."MimeType",'reader-photo' FROM p127_data."TblP127SubmissionPhoto" ph WHERE ph."SubmissionID"=p_id AND ph."Active"
 ON CONFLICT ("MediaID") DO NOTHING;
 INSERT INTO p127_data."TblP127MediaTranslation"("MediaID","Language","Caption","Alt")
 SELECT ph."PhotoID",s."Language",ph."Caption",ph."Caption" FROM p127_data."TblP127SubmissionPhoto" ph WHERE ph."SubmissionID"=p_id AND ph."Active"
 ON CONFLICT ("MediaID","Language") DO UPDATE SET "Caption"=excluded."Caption","Alt"=excluded."Alt";
 INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks")
 VALUES(pid,s."Language",s."Title",left(s."Body",240),true,jsonb_build_array(jsonb_build_object('type','paragraph','text',s."Body",'pairKey','reader-body')) || coalesce((SELECT jsonb_agg(jsonb_build_object('type','image','mediaId',ph."PhotoID",'pairKey','photo-'||ph."PhotoID"::text) ORDER BY ph."SortOrder",ph."PhotoID") FROM p127_data."TblP127SubmissionPhoto" ph WHERE ph."SubmissionID"=p_id AND ph."Active"),'[]'::jsonb))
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
REVOKE ALL ON FUNCTION public."P127ReaderPhotoUploadable"(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public."P127ReaderPhotoUploadable"(text) TO anon,authenticated;
REVOKE ALL ON FUNCTION public."P127RegisterReaderPhoto"(uuid,integer,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public."P127RegisterReaderPhoto"(uuid,integer,text) TO authenticated;
REVOKE ALL ON FUNCTION public."P127ReaderPhotos"(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public."P127ReaderPhotos"(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public."P127EditReaderPhoto"(uuid,integer,uuid,text,integer,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public."P127EditReaderPhoto"(uuid,integer,uuid,text,integer,boolean) TO authenticated;
COMMIT;
