-- Candidate; staging only; after 11 and 12. Legacy source is NULL until editor confirms.
BEGIN;
ALTER TABLE p127_data."TblP127Post" ADD COLUMN "SourceLanguage" text CHECK ("SourceLanguage" IN ('zh','en','ja'));
ALTER TABLE p127_data."TblP127PostTranslation" ADD COLUMN "NeedsReview" boolean NOT NULL DEFAULT false;
CREATE OR REPLACE FUNCTION public."P127SavePost"(p_doc jsonb) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE pid uuid; t jsonb; b jsonb; seen text[] := '{}'; n integer; original text; old_source jsonb; new_source jsonb; changed boolean;
BEGIN
 IF NOT public."P127IsEditor"() THEN RAISE EXCEPTION 'P127: editor access required'; END IF;
 IF p_doc IS NULL OR octet_length(p_doc::text)>600000 THEN RAISE EXCEPTION 'P127: document too large'; END IF;
 IF jsonb_typeof(p_doc->'translations') IS DISTINCT FROM 'array' OR jsonb_array_length(p_doc->'translations') NOT BETWEEN 1 AND 3 THEN RAISE EXCEPTION 'P127: invalid translations'; END IF;
 pid:=NULLIF(p_doc->>'PostID','')::uuid;
 original:=NULLIF(p_doc->>'SourceLanguage','');
 IF original IS NOT NULL AND original NOT IN ('zh','en','ja') THEN RAISE EXCEPTION 'P127: invalid source language'; END IF;
 IF pid IS NULL AND original IS NULL THEN RAISE EXCEPTION 'P127: source language required for new article'; END IF;
 IF pid IS NULL THEN
 INSERT INTO p127_data."TblP127Post"("Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder","SourceLanguage") VALUES
 (p_doc->>'Slug',p_doc->>'Category',p_doc->>'Status',NULLIF(p_doc->>'JourneyID','')::uuid,NULLIF(p_doc->>'RecordDate','')::date,NULLIF(p_doc->>'CheckedAt','')::date,COALESCE((p_doc->>'SortOrder')::integer,0),original) RETURNING "PostID" INTO pid;
 ELSE
 SELECT "SourceLanguage" INTO original FROM p127_data."TblP127Post" WHERE "PostID"=pid FOR UPDATE;
 IF original IS NOT NULL AND p_doc ? 'SourceLanguage' AND NULLIF(p_doc->>'SourceLanguage','') IS DISTINCT FROM original THEN RAISE EXCEPTION 'P127: existing source language cannot be changed'; END IF;
 original:=coalesce(original,NULLIF(p_doc->>'SourceLanguage',''));
 SELECT jsonb_build_array("Title","Summary","Blocks") INTO old_source FROM p127_data."TblP127PostTranslation" WHERE "PostID"=pid AND "Language"=original;
 UPDATE p127_data."TblP127Post" SET "Slug"=p_doc->>'Slug',"Category"=p_doc->>'Category',"Status"=p_doc->>'Status',
 "JourneyID"=NULLIF(p_doc->>'JourneyID','')::uuid,"RecordDate"=NULLIF(p_doc->>'RecordDate','')::date,"CheckedAt"=NULLIF(p_doc->>'CheckedAt','')::date,
 "SourceLanguage"=original,"SortOrder"=COALESCE((p_doc->>'SortOrder')::integer,0),"Revision"="Revision"+1,"UpdatedAt"=now()
 WHERE "PostID"=pid AND "Revision"=(p_doc->>'Revision')::integer;
 IF NOT FOUND THEN RAISE EXCEPTION 'P127: revision conflict; reload before editing'; END IF;
 END IF;
 -- Preserve omitted languages; explicit updates only.
 SELECT jsonb_build_array(x->>'Title',coalesce(x->>'Summary',''),x->'Blocks') INTO new_source FROM jsonb_array_elements(p_doc->'translations') x WHERE x->>'Language'=original;
 changed:=old_source IS NOT NULL AND new_source IS NOT NULL AND old_source IS DISTINCT FROM new_source;
 IF changed THEN UPDATE p127_data."TblP127PostTranslation" SET "NeedsReview"=true,"IsPublished"=false WHERE "PostID"=pid AND "Language"<>original; END IF;
 FOR t IN SELECT value FROM jsonb_array_elements(p_doc->'translations') LOOP
 IF t->>'Language' IS NULL OR t->>'Language' NOT IN ('zh','en','ja') OR t->>'Language'=ANY(seen) THEN RAISE EXCEPTION 'P127: invalid language'; END IF;
 seen:=array_append(seen,t->>'Language');
 IF jsonb_typeof(t->'Blocks') IS DISTINCT FROM 'array' OR jsonb_array_length(t->'Blocks')>150 THEN RAISE EXCEPTION 'P127: invalid blocks'; END IF;
 FOR b IN SELECT value FROM jsonb_array_elements(t->'Blocks') LOOP
 IF b->>'type' IS NULL OR b->>'type' NOT IN ('paragraph','heading','quote','list','image','file','link') OR length(COALESCE(b->>'text',''))>12000 THEN RAISE EXCEPTION 'P127: invalid block'; END IF;
 IF b->>'type'='link' AND (b->>'url' IS NULL OR b->>'url' !~ '^https://[^[:space:]]+$' OR length(b->>'url')>2048) THEN RAISE EXCEPTION 'P127: HTTPS link required'; END IF;
 IF b->>'type' IN ('image','file') THEN
 IF NOT EXISTS(SELECT 1 FROM p127_data."TblP127Media" WHERE "MediaID"=NULLIF(b->>'mediaId','')::uuid AND "PostID"=pid AND ((b->>'type'='image' AND "MimeType" LIKE 'image/%') OR (b->>'type'='file' AND "MimeType"='application/pdf'))) THEN RAISE EXCEPTION 'P127: media must belong to this post'; END IF;
 END IF;
 END LOOP;
 INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks","NeedsReview") VALUES
 (pid,t->>'Language',t->>'Title',COALESCE(t->>'Summary',''),COALESCE((t->>'IsPublished')::boolean,false) AND NOT (coalesce(changed,false) AND t->>'Language' IS DISTINCT FROM original),t->'Blocks',coalesce(changed,false) AND t->>'Language' IS DISTINCT FROM original)
 ON CONFLICT ("PostID","Language") DO UPDATE SET "Title"=excluded."Title","Summary"=excluded."Summary","Blocks"=excluded."Blocks",
 "NeedsReview"=CASE WHEN excluded."NeedsReview" THEN true WHEN coalesce((t->>'ReviewConfirmed')::boolean,false) THEN false ELSE p127_data."TblP127PostTranslation"."NeedsReview" END,
 "IsPublished"=excluded."IsPublished" AND NOT (CASE WHEN excluded."NeedsReview" THEN true WHEN coalesce((t->>'ReviewConfirmed')::boolean,false) THEN false ELSE p127_data."TblP127PostTranslation"."NeedsReview" END);
 END LOOP;
 IF original IS NOT NULL AND NOT EXISTS(SELECT 1 FROM p127_data."TblP127PostTranslation" WHERE "PostID"=pid AND "Language"=original) THEN RAISE EXCEPTION 'P127: source version required'; END IF;
 IF p_doc->>'Status'='published' AND NOT EXISTS(SELECT 1 FROM p127_data."TblP127PostTranslation" WHERE "PostID"=pid AND "IsPublished") THEN RAISE EXCEPTION 'P127: select at least one published language'; END IF;
 DELETE FROM p127_data."TblP127PostPlace" WHERE "PostID"=pid;
 INSERT INTO p127_data."TblP127PostPlace" SELECT pid,value::uuid FROM jsonb_array_elements_text(COALESCE(p_doc->'places','[]')) ON CONFLICT DO NOTHING;
 DELETE FROM p127_data."TblP127PostRoute" WHERE "PostID"=pid;
 INSERT INTO p127_data."TblP127PostRoute" SELECT pid,value::uuid FROM jsonb_array_elements_text(COALESCE(p_doc->'routes','[]')) ON CONFLICT DO NOTHING;
 RETURN pid;
END; $$;
CREATE OR REPLACE FUNCTION public."P127SaveMedia"(p_doc jsonb) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE t jsonb;
BEGIN
 IF NOT public."P127IsEditor"() THEN RAISE EXCEPTION 'P127: editor access required'; END IF;
 IF p_doc IS NULL OR octet_length(p_doc::text)>10000 OR jsonb_typeof(p_doc->'translations') IS DISTINCT FROM 'array' OR jsonb_array_length(p_doc->'translations')>3 THEN RAISE EXCEPTION 'P127: invalid media'; END IF;
 UPDATE p127_data."TblP127Media" SET "FocusX"=(p_doc->>'FocusX')::integer,"FocusY"=(p_doc->>'FocusY')::integer WHERE "MediaID"=(p_doc->>'MediaID')::uuid;
 IF NOT FOUND THEN RAISE EXCEPTION 'P127: media not found'; END IF;
 FOR t IN SELECT value FROM jsonb_array_elements(p_doc->'translations') LOOP
 INSERT INTO p127_data."TblP127MediaTranslation" VALUES((p_doc->>'MediaID')::uuid,t->>'Language',COALESCE(t->>'Caption',''),COALESCE(t->>'Alt',''))
 ON CONFLICT("MediaID","Language") DO UPDATE SET "Caption"=EXCLUDED."Caption","Alt"=EXCLUDED."Alt";
 END LOOP;
END; $$;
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
 INSERT INTO p127_data."TblP127Post"("Slug","Category","Status","RecordDate","SortOrder","SourceLanguage")
 VALUES('reader-'||s."SubmissionID"::text,'journal','published',s."RecordDate",200,s."Language") RETURNING "PostID" INTO pid;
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
 UPDATE p127_data."TblP127PostTranslation" SET "IsPublished"=false,"NeedsReview"=true WHERE "PostID"=pid AND "Language"<>s."Language";
 DELETE FROM p127_data."TblP127PostPlace" WHERE "PostID"=pid;
 INSERT INTO p127_data."TblP127PostPlace"("PostID","PlaceID") SELECT pid,x FROM unnest(s."PlaceIDs") x;
 UPDATE p127_data."TblP127Submission" SET "PostID"=pid WHERE "SubmissionID"=p_id;
 END IF;
 INSERT INTO p127_data."TblP127Review"("SubmissionID","Revision","ReviewerID","Decision","Note") VALUES(p_id,p_revision,auth.uid(),p_decision,coalesce(p_note,''));
 UPDATE p127_data."TblP127Submission" SET "State"=p_decision,"UpdatedAt"=now() WHERE "SubmissionID"=p_id;
END $$;

COMMIT;
