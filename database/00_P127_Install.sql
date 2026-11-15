BEGIN;
CREATE SCHEMA IF NOT EXISTS p127_data;

CREATE SCHEMA IF NOT EXISTS p127_data;
CREATE TABLE IF NOT EXISTS p127_data."TblP127Editor" (
 "UserID" uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
 "IsActive" boolean NOT NULL DEFAULT true, "CreatedAt" timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS p127_data."TblP127Place" (
 "PlaceID" uuid PRIMARY KEY DEFAULT gen_random_uuid(), "Slug" text NOT NULL UNIQUE CHECK ("Slug" ~ '^[a-z0-9-]{1,80}$'),
 "TitleZh" text NOT NULL CHECK (length("TitleZh") BETWEEN 1 AND 160), "TitleEn" text NOT NULL DEFAULT '' CHECK(length("TitleEn") <= 240),
 "AddressZh" text NOT NULL DEFAULT '', "AddressEn" text NOT NULL DEFAULT '', "OfficialURL" text NOT NULL DEFAULT '' CHECK("OfficialURL"='' OR "OfficialURL" ~ '^https://'),
 "SortOrder" integer NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS p127_data."TblP127Route" (
 "RouteID" uuid PRIMARY KEY DEFAULT gen_random_uuid(), "Slug" text NOT NULL UNIQUE CHECK ("Slug" ~ '^[a-z0-9-]{1,80}$'),
 "TitleZh" text NOT NULL, "TitleEn" text NOT NULL DEFAULT '',
 "FromPlaceID" uuid NOT NULL REFERENCES p127_data."TblP127Place"("PlaceID"), "ToPlaceID" uuid NOT NULL REFERENCES p127_data."TblP127Place"("PlaceID"),
 "SortOrder" integer NOT NULL DEFAULT 0, CHECK ("FromPlaceID"<>"ToPlaceID"));
CREATE TABLE IF NOT EXISTS p127_data."TblP127Journey" (
 "JourneyID" uuid PRIMARY KEY DEFAULT gen_random_uuid(), "TitleZh" text NOT NULL, "TitleEn" text NOT NULL DEFAULT '',
 "Year" integer NOT NULL CHECK("Year" BETWEEN 1900 AND 2200),
 "PlannedStart" date, "PlannedEnd" date, "ActualStart" date, "ActualEnd" date,
 "Status" text NOT NULL DEFAULT 'planning' CHECK("Status" IN ('planning','completed')),
 CHECK("PlannedEnd">="PlannedStart"), CHECK("ActualEnd">="ActualStart"));
CREATE TABLE IF NOT EXISTS p127_data."TblP127Post" (
 "PostID" uuid PRIMARY KEY DEFAULT gen_random_uuid(), "Slug" text NOT NULL UNIQUE CHECK("Slug" ~ '^[a-z0-9-]{1,80}$'),
 "Category" text NOT NULL CHECK("Category" IN ('about','mountains','routes','journal','prepare','books')),
 "Status" text NOT NULL DEFAULT 'draft' CHECK("Status" IN ('draft','published','private')),
 "JourneyID" uuid REFERENCES p127_data."TblP127Journey"("JourneyID") ON DELETE SET NULL,
 "RecordDate" date, "CheckedAt" date, "SortOrder" integer NOT NULL DEFAULT 0,
 "Revision" integer NOT NULL DEFAULT 1, "CreatedAt" timestamptz NOT NULL DEFAULT now(), "UpdatedAt" timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS p127_data."TblP127PostTranslation" (
 "PostID" uuid NOT NULL REFERENCES p127_data."TblP127Post"("PostID") ON DELETE CASCADE,
 "Language" text NOT NULL CHECK("Language" IN ('zh','en')), "Title" text NOT NULL CHECK(length("Title") BETWEEN 1 AND 240),
 "Summary" text NOT NULL DEFAULT '' CHECK(length("Summary")<=1200),
 "IsPublished" boolean NOT NULL DEFAULT false,
 "Blocks" jsonb NOT NULL DEFAULT '[]' CHECK(jsonb_typeof("Blocks")='array' AND jsonb_array_length("Blocks")<=150),
 PRIMARY KEY("PostID","Language"));
CREATE TABLE IF NOT EXISTS p127_data."TblP127PostPlace" (
 "PostID" uuid REFERENCES p127_data."TblP127Post"("PostID") ON DELETE CASCADE,
 "PlaceID" uuid REFERENCES p127_data."TblP127Place"("PlaceID"), PRIMARY KEY("PostID","PlaceID"));
CREATE TABLE IF NOT EXISTS p127_data."TblP127PostRoute" (
 "PostID" uuid REFERENCES p127_data."TblP127Post"("PostID") ON DELETE CASCADE,
 "RouteID" uuid REFERENCES p127_data."TblP127Route"("RouteID"), PRIMARY KEY("PostID","RouteID"));
CREATE TABLE IF NOT EXISTS p127_data."TblP127Media" (
 "MediaID" uuid PRIMARY KEY DEFAULT gen_random_uuid(), "PostID" uuid NOT NULL REFERENCES p127_data."TblP127Post"("PostID") ON DELETE CASCADE,
 "Path" text NOT NULL UNIQUE, "MimeType" text NOT NULL CHECK("MimeType" IN ('image/jpeg','image/png','image/webp','application/pdf')),
 "OriginalName" text NOT NULL CHECK(length("OriginalName")<=240), "FocusX" integer NOT NULL DEFAULT 50 CHECK("FocusX" BETWEEN 0 AND 100),
 "FocusY" integer NOT NULL DEFAULT 50 CHECK("FocusY" BETWEEN 0 AND 100), "CreatedAt" timestamptz NOT NULL DEFAULT now());
CREATE TABLE IF NOT EXISTS p127_data."TblP127MediaTranslation" (
 "MediaID" uuid REFERENCES p127_data."TblP127Media"("MediaID") ON DELETE CASCADE,
 "Language" text CHECK("Language" IN ('zh','en')), "Caption" text NOT NULL DEFAULT '' CHECK(length("Caption")<=1200),
 "Alt" text NOT NULL DEFAULT '' CHECK(length("Alt")<=500), PRIMARY KEY("MediaID","Language"));
CREATE TABLE IF NOT EXISTS p127_data."TblP127Reaction" (
 "PostID" uuid REFERENCES p127_data."TblP127Post"("PostID") ON DELETE CASCADE,
 "VisitorID" uuid NOT NULL, "CreatedAt" timestamptz NOT NULL DEFAULT now(), PRIMARY KEY("PostID","VisitorID"));


CREATE INDEX IF NOT EXISTS "idx_TblP127Post_Category" ON p127_data."TblP127Post"("Category","Status","SortOrder");
CREATE INDEX IF NOT EXISTS "idx_TblP127Post_Journey" ON p127_data."TblP127Post"("JourneyID");
CREATE INDEX IF NOT EXISTS "idx_TblP127Media_Post" ON p127_data."TblP127Media"("PostID");
CREATE INDEX IF NOT EXISTS "idx_TblP127PostPlace_Place" ON p127_data."TblP127PostPlace"("PlaceID");
CREATE INDEX IF NOT EXISTS "idx_TblP127PostRoute_Route" ON p127_data."TblP127PostRoute"("RouteID");

-- V0.1 使用 RPC，不建立 View。


CREATE OR REPLACE FUNCTION public."P127IsEditor"() RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT EXISTS(SELECT 1 FROM p127_data."TblP127Editor" WHERE "UserID"=auth.uid() AND "IsActive"); $$;
CREATE OR REPLACE FUNCTION public."P127MediaReadable"(p_path text) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT public."P127IsEditor"() OR EXISTS (
 SELECT 1 FROM p127_data."TblP127Media" m JOIN p127_data."TblP127Post" p USING("PostID")
 JOIN p127_data."TblP127PostTranslation" t USING("PostID")
 WHERE m."Path"=p_path AND p."Status"='published' AND t."IsPublished"
 AND EXISTS(SELECT 1 FROM jsonb_array_elements(t."Blocks") b WHERE b->>'mediaId'=m."MediaID"::text)); $$;
CREATE OR REPLACE FUNCTION public."P127GetContent"(p_manage boolean DEFAULT false) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
DECLARE result jsonb;
BEGIN
 IF p_manage AND NOT public."P127IsEditor"() THEN RAISE EXCEPTION 'P127: editor access required'; END IF;
 SELECT jsonb_build_object(
 'posts',COALESCE((SELECT jsonb_agg(to_jsonb(p) || jsonb_build_object(
 'translations',COALESCE((SELECT jsonb_agg(t) FROM p127_data."TblP127PostTranslation" t WHERE t."PostID"=p."PostID" AND (p_manage OR t."IsPublished")),'[]'::jsonb),
 'places',COALESCE((SELECT jsonb_agg("PlaceID") FROM p127_data."TblP127PostPlace" WHERE "PostID"=p."PostID"),'[]'::jsonb),
 'routes',COALESCE((SELECT jsonb_agg("RouteID") FROM p127_data."TblP127PostRoute" WHERE "PostID"=p."PostID"),'[]'::jsonb),
 'thanks',(SELECT count(*) FROM p127_data."TblP127Reaction" WHERE "PostID"=p."PostID")) ORDER BY p."SortOrder",p."RecordDate" DESC NULLS LAST,p."CreatedAt")
 FROM p127_data."TblP127Post" p WHERE p_manage OR (p."Status"='published' AND EXISTS(SELECT 1 FROM p127_data."TblP127PostTranslation" t WHERE t."PostID"=p."PostID" AND t."IsPublished"))),'[]'::jsonb),
 'places',COALESCE((SELECT jsonb_agg(p ORDER BY "SortOrder") FROM p127_data."TblP127Place" p),'[]'::jsonb),
 'routes',COALESCE((SELECT jsonb_agg(r ORDER BY "SortOrder") FROM p127_data."TblP127Route" r),'[]'::jsonb),
 'journeys',COALESCE((SELECT jsonb_agg(j ORDER BY "Year" DESC) FROM p127_data."TblP127Journey" j),'[]'::jsonb),
 'media',COALESCE((SELECT jsonb_agg(to_jsonb(m) || jsonb_build_object('translations',COALESCE((SELECT jsonb_agg(t) FROM p127_data."TblP127MediaTranslation" t WHERE t."MediaID"=m."MediaID" AND (p_manage OR EXISTS(SELECT 1 FROM p127_data."TblP127PostTranslation" pt WHERE pt."PostID"=m."PostID" AND pt."Language"=t."Language" AND pt."IsPublished"))),'[]'::jsonb)))
 FROM p127_data."TblP127Media" m WHERE p_manage OR public."P127MediaReadable"(m."Path")),'[]'::jsonb)) INTO result;
 RETURN result;
END; $$;
CREATE OR REPLACE FUNCTION public."P127SavePost"(p_doc jsonb) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE pid uuid; t jsonb; b jsonb; seen text[] := '{}'; n integer;
BEGIN
 IF NOT public."P127IsEditor"() THEN RAISE EXCEPTION 'P127: editor access required'; END IF;
 IF p_doc IS NULL OR octet_length(p_doc::text)>600000 THEN RAISE EXCEPTION 'P127: document too large'; END IF;
 IF jsonb_typeof(p_doc->'translations') IS DISTINCT FROM 'array' OR jsonb_array_length(p_doc->'translations') NOT BETWEEN 1 AND 2 THEN RAISE EXCEPTION 'P127: invalid translations'; END IF;
 pid:=NULLIF(p_doc->>'PostID','')::uuid;
 IF pid IS NULL THEN
 INSERT INTO p127_data."TblP127Post"("Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder") VALUES
 (p_doc->>'Slug',p_doc->>'Category',p_doc->>'Status',NULLIF(p_doc->>'JourneyID','')::uuid,NULLIF(p_doc->>'RecordDate','')::date,NULLIF(p_doc->>'CheckedAt','')::date,COALESCE((p_doc->>'SortOrder')::integer,0)) RETURNING "PostID" INTO pid;
 ELSE
 UPDATE p127_data."TblP127Post" SET "Slug"=p_doc->>'Slug',"Category"=p_doc->>'Category',"Status"=p_doc->>'Status',
 "JourneyID"=NULLIF(p_doc->>'JourneyID','')::uuid,"RecordDate"=NULLIF(p_doc->>'RecordDate','')::date,"CheckedAt"=NULLIF(p_doc->>'CheckedAt','')::date,
 "SortOrder"=COALESCE((p_doc->>'SortOrder')::integer,0),"Revision"="Revision"+1,"UpdatedAt"=now()
 WHERE "PostID"=pid AND "Revision"=(p_doc->>'Revision')::integer;
 IF NOT FOUND THEN RAISE EXCEPTION 'P127: revision conflict; reload before editing'; END IF;
 END IF;
 DELETE FROM p127_data."TblP127PostTranslation" WHERE "PostID"=pid;
 FOR t IN SELECT value FROM jsonb_array_elements(p_doc->'translations') LOOP
 IF t->>'Language' IS NULL OR t->>'Language' NOT IN ('zh','en') OR t->>'Language'=ANY(seen) THEN RAISE EXCEPTION 'P127: invalid language'; END IF;
 seen:=array_append(seen,t->>'Language');
 IF jsonb_typeof(t->'Blocks') IS DISTINCT FROM 'array' OR jsonb_array_length(t->'Blocks')>150 THEN RAISE EXCEPTION 'P127: invalid blocks'; END IF;
 FOR b IN SELECT value FROM jsonb_array_elements(t->'Blocks') LOOP
 IF b->>'type' IS NULL OR b->>'type' NOT IN ('paragraph','heading','quote','list','image','file','link') OR length(COALESCE(b->>'text',''))>12000 THEN RAISE EXCEPTION 'P127: invalid block'; END IF;
 IF b->>'type'='link' AND (b->>'url' IS NULL OR b->>'url' !~ '^https://[^[:space:]]+$' OR length(b->>'url')>2048) THEN RAISE EXCEPTION 'P127: HTTPS link required'; END IF;
 IF b->>'type' IN ('image','file') THEN
 IF NOT EXISTS(SELECT 1 FROM p127_data."TblP127Media" WHERE "MediaID"=NULLIF(b->>'mediaId','')::uuid AND "PostID"=pid AND ((b->>'type'='image' AND "MimeType" LIKE 'image/%') OR (b->>'type'='file' AND "MimeType"='application/pdf'))) THEN RAISE EXCEPTION 'P127: media must belong to this post'; END IF;
 END IF;
 END LOOP;
 INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES
 (pid,t->>'Language',t->>'Title',COALESCE(t->>'Summary',''),COALESCE((t->>'IsPublished')::boolean,false),t->'Blocks');
 END LOOP;
 IF p_doc->>'Status'='published' AND NOT EXISTS(SELECT 1 FROM p127_data."TblP127PostTranslation" WHERE "PostID"=pid AND "IsPublished") THEN RAISE EXCEPTION 'P127: select at least one published language'; END IF;
 DELETE FROM p127_data."TblP127PostPlace" WHERE "PostID"=pid;
 INSERT INTO p127_data."TblP127PostPlace" SELECT pid,value::uuid FROM jsonb_array_elements_text(COALESCE(p_doc->'places','[]')) ON CONFLICT DO NOTHING;
 DELETE FROM p127_data."TblP127PostRoute" WHERE "PostID"=pid;
 INSERT INTO p127_data."TblP127PostRoute" SELECT pid,value::uuid FROM jsonb_array_elements_text(COALESCE(p_doc->'routes','[]')) ON CONFLICT DO NOTHING;
 RETURN pid;
END; $$;
CREATE OR REPLACE FUNCTION public."P127SaveCatalog"(p_kind text,p_doc jsonb) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE id uuid;
BEGIN
 IF NOT public."P127IsEditor"() THEN RAISE EXCEPTION 'P127: editor access required'; END IF;
 IF p_doc IS NULL OR octet_length(p_doc::text)>16000 OR length(COALESCE(p_doc->>'TitleZh','')) NOT BETWEEN 1 AND 160 OR length(COALESCE(p_doc->>'TitleEn',''))>240 THEN RAISE EXCEPTION 'P127: invalid catalog'; END IF;
 IF p_kind='places' THEN
 id:=COALESCE(NULLIF(p_doc->>'PlaceID','')::uuid,gen_random_uuid());
 INSERT INTO p127_data."TblP127Place" VALUES(id,p_doc->>'Slug',p_doc->>'TitleZh',COALESCE(p_doc->>'TitleEn',''),COALESCE(p_doc->>'AddressZh',''),COALESCE(p_doc->>'AddressEn',''),COALESCE(p_doc->>'OfficialURL',''),COALESCE((p_doc->>'SortOrder')::integer,0))
 ON CONFLICT("PlaceID") DO UPDATE SET "Slug"=EXCLUDED."Slug","TitleZh"=EXCLUDED."TitleZh","TitleEn"=EXCLUDED."TitleEn","AddressZh"=EXCLUDED."AddressZh","AddressEn"=EXCLUDED."AddressEn","OfficialURL"=EXCLUDED."OfficialURL","SortOrder"=EXCLUDED."SortOrder";
 ELSIF p_kind='routes' THEN
 id:=COALESCE(NULLIF(p_doc->>'RouteID','')::uuid,gen_random_uuid());
 INSERT INTO p127_data."TblP127Route" VALUES(id,p_doc->>'Slug',p_doc->>'TitleZh',COALESCE(p_doc->>'TitleEn',''),(p_doc->>'FromPlaceID')::uuid,(p_doc->>'ToPlaceID')::uuid,COALESCE((p_doc->>'SortOrder')::integer,0))
 ON CONFLICT("RouteID") DO UPDATE SET "Slug"=EXCLUDED."Slug","TitleZh"=EXCLUDED."TitleZh","TitleEn"=EXCLUDED."TitleEn","FromPlaceID"=EXCLUDED."FromPlaceID","ToPlaceID"=EXCLUDED."ToPlaceID","SortOrder"=EXCLUDED."SortOrder";
 ELSIF p_kind='journeys' THEN
 id:=COALESCE(NULLIF(p_doc->>'JourneyID','')::uuid,gen_random_uuid());
 INSERT INTO p127_data."TblP127Journey" VALUES(id,p_doc->>'TitleZh',COALESCE(p_doc->>'TitleEn',''),(p_doc->>'Year')::integer,NULLIF(p_doc->>'PlannedStart','')::date,NULLIF(p_doc->>'PlannedEnd','')::date,NULLIF(p_doc->>'ActualStart','')::date,NULLIF(p_doc->>'ActualEnd','')::date,p_doc->>'Status')
 ON CONFLICT("JourneyID") DO UPDATE SET "TitleZh"=EXCLUDED."TitleZh","TitleEn"=EXCLUDED."TitleEn","Year"=EXCLUDED."Year","PlannedStart"=EXCLUDED."PlannedStart","PlannedEnd"=EXCLUDED."PlannedEnd","ActualStart"=EXCLUDED."ActualStart","ActualEnd"=EXCLUDED."ActualEnd","Status"=EXCLUDED."Status";
 ELSE RAISE EXCEPTION 'P127: invalid catalog type'; END IF;
 RETURN id;
END; $$;
CREATE OR REPLACE FUNCTION public."P127RegisterMedia"(p_post uuid,p_name text,p_mime text) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE mid uuid:=gen_random_uuid(); path text; ext text;
BEGIN
 IF NOT public."P127IsEditor"() THEN RAISE EXCEPTION 'P127: editor access required'; END IF;
 ext:=CASE p_mime WHEN 'image/jpeg' THEN 'jpg' WHEN 'image/png' THEN 'png' WHEN 'image/webp' THEN 'webp' WHEN 'application/pdf' THEN 'pdf' END;
 IF ext IS NULL OR p_name IS NULL OR length(p_name) NOT BETWEEN 1 AND 240 THEN RAISE EXCEPTION 'P127: unsupported file'; END IF;
 path:=p_post::text||'/'||mid::text||'.'||ext;
 INSERT INTO p127_data."TblP127Media"("MediaID","PostID","Path","MimeType","OriginalName") VALUES(mid,p_post,path,p_mime,p_name);
 RETURN jsonb_build_object('MediaID',mid,'Path',path);
END; $$;
CREATE OR REPLACE FUNCTION public."P127SaveMedia"(p_doc jsonb) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE t jsonb;
BEGIN
 IF NOT public."P127IsEditor"() THEN RAISE EXCEPTION 'P127: editor access required'; END IF;
 IF p_doc IS NULL OR octet_length(p_doc::text)>10000 OR jsonb_typeof(p_doc->'translations') IS DISTINCT FROM 'array' OR jsonb_array_length(p_doc->'translations')>2 THEN RAISE EXCEPTION 'P127: invalid media'; END IF;
 UPDATE p127_data."TblP127Media" SET "FocusX"=(p_doc->>'FocusX')::integer,"FocusY"=(p_doc->>'FocusY')::integer WHERE "MediaID"=(p_doc->>'MediaID')::uuid;
 IF NOT FOUND THEN RAISE EXCEPTION 'P127: media not found'; END IF;
 FOR t IN SELECT value FROM jsonb_array_elements(p_doc->'translations') LOOP
 INSERT INTO p127_data."TblP127MediaTranslation" VALUES((p_doc->>'MediaID')::uuid,t->>'Language',COALESCE(t->>'Caption',''),COALESCE(t->>'Alt',''))
 ON CONFLICT("MediaID","Language") DO UPDATE SET "Caption"=EXCLUDED."Caption","Alt"=EXCLUDED."Alt";
 END LOOP;
END; $$;
CREATE OR REPLACE FUNCTION public."P127ForgetMedia"(p_media uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT public."P127IsEditor"() THEN RAISE EXCEPTION 'P127: editor access required'; END IF;
 IF EXISTS(SELECT 1 FROM p127_data."TblP127PostTranslation" t,jsonb_array_elements(t."Blocks") b WHERE b->>'mediaId'=p_media::text) THEN RAISE EXCEPTION 'P127: remove media blocks and save both languages first'; END IF;
 DELETE FROM p127_data."TblP127Media" WHERE "MediaID"=p_media;
END; $$;
CREATE OR REPLACE FUNCTION public."P127Thank"(p_post uuid,p_visitor uuid) RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF p_visitor IS NULL OR NOT EXISTS(SELECT 1 FROM p127_data."TblP127Post" p JOIN p127_data."TblP127PostTranslation" t USING("PostID") WHERE p."PostID"=p_post AND p."Status"='published' AND t."IsPublished") THEN RAISE EXCEPTION 'P127: content unavailable'; END IF;
 INSERT INTO p127_data."TblP127Reaction"("PostID","VisitorID") VALUES(p_post,p_visitor) ON CONFLICT DO NOTHING;
 RETURN (SELECT count(*) FROM p127_data."TblP127Reaction" WHERE "PostID"=p_post);
END; $$;


ALTER TABLE p127_data."TblP127Editor" ENABLE ROW LEVEL SECURITY;
ALTER TABLE p127_data."TblP127Place" ENABLE ROW LEVEL SECURITY;
ALTER TABLE p127_data."TblP127Route" ENABLE ROW LEVEL SECURITY;
ALTER TABLE p127_data."TblP127Journey" ENABLE ROW LEVEL SECURITY;
ALTER TABLE p127_data."TblP127Post" ENABLE ROW LEVEL SECURITY;
ALTER TABLE p127_data."TblP127PostTranslation" ENABLE ROW LEVEL SECURITY;
ALTER TABLE p127_data."TblP127PostPlace" ENABLE ROW LEVEL SECURITY;
ALTER TABLE p127_data."TblP127PostRoute" ENABLE ROW LEVEL SECURITY;
ALTER TABLE p127_data."TblP127Media" ENABLE ROW LEVEL SECURITY;
ALTER TABLE p127_data."TblP127MediaTranslation" ENABLE ROW LEVEL SECURITY;
ALTER TABLE p127_data."TblP127Reaction" ENABLE ROW LEVEL SECURITY;


-- Application tables are RPC-only: no anon/authenticated table policies or privileges.
-- Shared Storage exception: only P127 policies and bucket row are created; existing grants/policies are untouched.
INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 VALUES('p127-media','p127-media',false,15728640,ARRAY['image/jpeg','image/png','image/webp','application/pdf'])
 ON CONFLICT(id) DO NOTHING;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM storage.buckets WHERE id='p127-media' AND public) THEN RAISE EXCEPTION 'P127: existing bucket must be private; stop and inspect'; END IF;
END $$;
DROP POLICY IF EXISTS "P127 media read" ON storage.objects;
CREATE POLICY "P127 media read" ON storage.objects FOR SELECT TO anon,authenticated
 USING(bucket_id='p127-media' AND public."P127MediaReadable"(name));
DROP POLICY IF EXISTS "P127 media insert" ON storage.objects;
CREATE POLICY "P127 media insert" ON storage.objects FOR INSERT TO authenticated
 WITH CHECK(bucket_id='p127-media' AND public."P127IsEditor"());
DROP POLICY IF EXISTS "P127 media delete" ON storage.objects;
CREATE POLICY "P127 media delete" ON storage.objects FOR DELETE TO authenticated
 USING(bucket_id='p127-media' AND public."P127IsEditor"());
DROP POLICY IF EXISTS "P127 guard select" ON storage.objects;
CREATE POLICY "P127 guard select" ON storage.objects AS RESTRICTIVE FOR SELECT TO anon,authenticated
USING(bucket_id <> 'p127-media' OR (public."P127MediaReadable"(name)));
DROP POLICY IF EXISTS "P127 guard insert" ON storage.objects;
CREATE POLICY "P127 guard insert" ON storage.objects AS RESTRICTIVE FOR INSERT TO anon,authenticated
WITH CHECK(bucket_id <> 'p127-media' OR (public."P127IsEditor"()));
DROP POLICY IF EXISTS "P127 guard delete" ON storage.objects;
CREATE POLICY "P127 guard delete" ON storage.objects AS RESTRICTIVE FOR DELETE TO anon,authenticated
USING(bucket_id <> 'p127-media' OR (public."P127IsEditor"()));
DROP POLICY IF EXISTS "P127 guard update" ON storage.objects;
CREATE POLICY "P127 guard update" ON storage.objects AS RESTRICTIVE FOR UPDATE TO anon,authenticated
USING(bucket_id <> 'p127-media' OR (false));


REVOKE ALL ON TABLE p127_data."TblP127Editor" FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE p127_data."TblP127Place" FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE p127_data."TblP127Route" FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE p127_data."TblP127Journey" FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE p127_data."TblP127Post" FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE p127_data."TblP127PostTranslation" FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE p127_data."TblP127PostPlace" FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE p127_data."TblP127PostRoute" FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE p127_data."TblP127Media" FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE p127_data."TblP127MediaTranslation" FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE p127_data."TblP127Reaction" FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public."P127IsEditor"() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public."P127IsEditor"() TO anon, authenticated;
REVOKE ALL ON FUNCTION public."P127MediaReadable"(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public."P127MediaReadable"(text) TO anon, authenticated;
REVOKE ALL ON FUNCTION public."P127GetContent"(boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public."P127GetContent"(boolean) TO anon, authenticated;
REVOKE ALL ON FUNCTION public."P127SavePost"(jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public."P127SavePost"(jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public."P127SaveCatalog"(text,jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public."P127SaveCatalog"(text,jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public."P127RegisterMedia"(uuid,text,text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public."P127RegisterMedia"(uuid,text,text) TO authenticated;
REVOKE ALL ON FUNCTION public."P127SaveMedia"(jsonb) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public."P127SaveMedia"(jsonb) TO authenticated;
REVOKE ALL ON FUNCTION public."P127ForgetMedia"(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public."P127ForgetMedia"(uuid) TO authenticated;
REVOKE ALL ON FUNCTION public."P127Thank"(uuid,uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public."P127Thank"(uuid,uuid) TO anon, authenticated;


-- Editorial starting content, not verified transport or travel reports. Reruns never overwrite edits.
INSERT INTO p127_data."TblP127Place"("PlaceID","Slug","TitleZh","TitleEn","AddressZh","AddressEn","OfficialURL","SortOrder") VALUES('12700000-0000-4000-8000-000000000001','dharma-drum','法鼓山','Dharma Drum Mountain','','','',1) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Place"("PlaceID","Slug","TitleZh","TitleEn","AddressZh","AddressEn","OfficialURL","SortOrder") VALUES('12700000-0000-4000-8000-000000000002','chung-tai','中台禪寺','Chung Tai Chan Monastery','','','',2) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Place"("PlaceID","Slug","TitleZh","TitleEn","AddressZh","AddressEn","OfficialURL","SortOrder") VALUES('12700000-0000-4000-8000-000000000003','fo-guang','佛光山','Fo Guang Shan','','','',3) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Place"("PlaceID","Slug","TitleZh","TitleEn","AddressZh","AddressEn","OfficialURL","SortOrder") VALUES('12700000-0000-4000-8000-000000000004','jing-si','靜思精舍','Jing Si Abode','','','',4) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Route"("RouteID","Slug","TitleZh","TitleEn","FromPlaceID","ToPlaceID","SortOrder") VALUES('12700000-0000-4000-8000-000000000011','journey-1','靜思精舍—法鼓山','Jing Si Abode — Dharma Drum Mountain','12700000-0000-4000-8000-000000000004','12700000-0000-4000-8000-000000000001',1) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Route"("RouteID","Slug","TitleZh","TitleEn","FromPlaceID","ToPlaceID","SortOrder") VALUES('12700000-0000-4000-8000-000000000012','journey-2','法鼓山—中台禪寺','Dharma Drum Mountain — Chung Tai Chan Monastery','12700000-0000-4000-8000-000000000001','12700000-0000-4000-8000-000000000002',2) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Route"("RouteID","Slug","TitleZh","TitleEn","FromPlaceID","ToPlaceID","SortOrder") VALUES('12700000-0000-4000-8000-000000000013','journey-3','中台禪寺—佛光山','Chung Tai Chan Monastery — Fo Guang Shan','12700000-0000-4000-8000-000000000002','12700000-0000-4000-8000-000000000003',3) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Route"("RouteID","Slug","TitleZh","TitleEn","FromPlaceID","ToPlaceID","SortOrder") VALUES('12700000-0000-4000-8000-000000000014','journey-4','佛光山—靜思精舍','Fo Guang Shan — Jing Si Abode','12700000-0000-4000-8000-000000000003','12700000-0000-4000-8000-000000000004',4) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Journey"("JourneyID","TitleZh","TitleEn","Year","PlannedStart","PlannedEnd","ActualStart","ActualEnd","Status") VALUES('12700000-0000-4000-8000-000000000020','2026・第一次走四山','2026 · A first journey',2026,NULL,NULL,NULL,NULL,'planning') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Post"("PostID","Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder","Revision","CreatedAt","UpdatedAt") VALUES('12700000-0000-4000-8000-000000000101','why-this-journey','about','published',NULL,NULL,NULL,101,1,'2026-09-21T00:00:00Z','2026-09-21T00:00:00Z') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000101','zh','為什麼走這一趟','帶著自己的信念，走近他人的善意。',true,'[{"type": "paragraph", "text": "我在慈濟工作，看見許多人把關懷化為日常的行動，也因此想走出去，看看自己熟悉的圈子之外，還有哪些溫暖的力量。"}, {"type": "paragraph", "text": "回望戰後不到百年的台灣，慈濟、佛光、中台、法鼓等佛教團體逐漸成長，各自發展出回應社會需要的方式。每當想到這座島上，有這麼多人長年投入照顧、教育與助人的工作，我便心懷感謝，也想更靠近一些，理解這些力量如何形成，又如何延續。"}, {"type": "paragraph", "text": "我並非佛教徒。我相信物質世界的規律，相信科學能帶領我們理解宇宙。但這份信念，並不妨礙我敬重有信仰的人。我未必接受相同的解釋，卻能感受他們伸手助人的真誠。"}, {"type": "paragraph", "text": "於是，我想每年留幾天，以四座名山為停留的地方，繞台灣走一回。向主人致意，安靜看看；若事先聯繫到合適的機會，也幫忙掃地、整理環境，或做一點農務。在四山之間，搭車、走路、住上一晚，認識沿途的人與生活。"}, {"type": "paragraph", "text": "我嚮往西班牙的朝聖之路，也嚮往日本的四國遍路。這份嚮往讓我回頭看見，台灣也有值得用一段旅程來認識的故事。"}, {"type": "paragraph", "text": "四座名山，是我開始理解這些故事的入口。希望有一天，來自不同地方、懷抱不同信念的人，也願意循著這條路，看看台灣如何在人與人之間，實踐關懷。"}, {"type": "quote", "text": "這條路，先從我的一次出發開始。"}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000101','en','Why make this journey?','Bring your own beliefs. Meet the kindness of others.',true,'[{"type": "paragraph", "text": "I work at Tzu Chi, where I see care expressed through everyday actions. This has made me want to step beyond my familiar surroundings and discover other sources of warmth in society."}, {"type": "paragraph", "text": "In the decades since the war, Buddhist communities including Tzu Chi, Fo Guang Shan, Chung Tai and Dharma Drum Mountain have grown in Taiwan, each developing its own ways to respond to social needs. I feel grateful for the people who devote themselves to care, education and helping others. I want to understand how that commitment begins and how it endures."}, {"type": "paragraph", "text": "I am not a Buddhist. I believe in the laws of the physical world and in science as a way to understand the universe. That conviction does not keep me from respecting people of faith. We may explain the world differently, yet I can appreciate the sincerity of their care for others."}, {"type": "paragraph", "text": "I hope to set aside a few days each year to travel around Taiwan, stopping at these four places. I will greet my hosts and take time to observe. If a suitable opportunity can be arranged in advance, I would also like to help with simple tasks. Between the four stops, there will be buses, trains, walks and overnight stays: opportunities to encounter everyday life."}, {"type": "paragraph", "text": "I have long been drawn to the Camino in Spain and the Shikoku pilgrimage in Japan. That longing has helped me notice the stories here in Taiwan that are worth discovering through a journey."}, {"type": "paragraph", "text": "These four places are my starting points. I hope that people from different places and with different beliefs will one day follow this route and see how care takes shape between people in Taiwan."}, {"type": "quote", "text": "This route begins with one departure: my own."}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Post"("PostID","Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder","Revision","CreatedAt","UpdatedAt") VALUES('12700000-0000-4000-8000-000000000102','how-to-use','about','published',NULL,NULL,NULL,102,1,'2026-09-21T00:00:00Z','2026-09-21T00:00:00Z') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000102','zh','這條路，怎麼走？','一次走完，或分次到訪。把時間留給途中。',true,'[{"type": "paragraph", "text": "四個停留點提供方向，旅程的節奏則由你決定。可以一次走完，也可以分次到訪；可以順時針，也可以逆時針。"}, {"type": "paragraph", "text": "出發前，閱讀四山介紹與路線指南，確認參訪規定及當日交通。途中依自己的信念表達敬意，尊重現場作息與拍攝規定。"}, {"type": "paragraph", "text": "本網站是個人的文化旅行與寫作計畫，並非四個團體共同主辦的官方路線。四山之間的連線表示旅行順序，不代表連續步道。"}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000102','en','A route of your own','Travel in one journey or return in stages.',true,'[{"type": "paragraph", "text": "The four stops give the journey a shape; you choose its pace. Complete the circuit in one trip or visit in stages, in either direction."}, {"type": "paragraph", "text": "Read the guides before leaving and confirm current visiting arrangements and transport. Express respect in a way consistent with your beliefs, and follow local routines and photography rules."}, {"type": "paragraph", "text": "This is a personal cultural travel and writing project, not an official route jointly operated by the four communities. Connections between the stops show a possible sequence, not a continuous walking trail."}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Post"("PostID","Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder","Revision","CreatedAt","UpdatedAt") VALUES('12700000-0000-4000-8000-000000000110','dharma-drum','mountains','published',NULL,NULL,NULL,110,1,'2026-09-21T00:00:00Z','2026-09-21T00:00:00Z') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000110','zh','法鼓山','四山之一・停留、觀察，慢慢理解。',true,'[{"type": "paragraph", "text": "這裡是台灣四山之路的四個主要到訪點之一。第一次的旅行，希望留下一段從容的停留，看看人們如何在日常中實踐信念。"}, {"type": "heading", "text": "參訪前"}, {"type": "paragraph", "text": "詳細交通、開放時段與參訪規定尚待查核整理，請以道場官方公告為準。若希望參與服務，須事先聯繫確認。"}, {"type": "heading", "text": "留給旅程的空白"}, {"type": "paragraph", "text": "參訪後，這裡會逐步加入實際觀察、照片與相關手記。"}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000110','en','Dharma Drum Mountain','One of four places to pause, observe and understand.',true,'[{"type": "paragraph", "text": "This is one of the four main stops on the Taiwan Four Mountains Route. On my first visit, I hope to take time to observe how people live out their beliefs in everyday life."}, {"type": "heading", "text": "Before visiting"}, {"type": "paragraph", "text": "Transport details, opening times and visiting arrangements are still being checked. Consult official announcements before departure. Any volunteering must be arranged in advance."}, {"type": "heading", "text": "Room for the journey"}, {"type": "paragraph", "text": "Observations, photographs and journal entries will be added after the visit."}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostPlace"("PostID","PlaceID") VALUES('12700000-0000-4000-8000-000000000110','12700000-0000-4000-8000-000000000001') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Post"("PostID","Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder","Revision","CreatedAt","UpdatedAt") VALUES('12700000-0000-4000-8000-000000000111','chung-tai','mountains','published',NULL,NULL,NULL,111,1,'2026-09-21T00:00:00Z','2026-09-21T00:00:00Z') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000111','zh','中台禪寺','四山之一・停留、觀察，慢慢理解。',true,'[{"type": "paragraph", "text": "這裡是台灣四山之路的四個主要到訪點之一。第一次的旅行，希望留下一段從容的停留，看看人們如何在日常中實踐信念。"}, {"type": "heading", "text": "參訪前"}, {"type": "paragraph", "text": "詳細交通、開放時段與參訪規定尚待查核整理，請以道場官方公告為準。若希望參與服務，須事先聯繫確認。"}, {"type": "heading", "text": "留給旅程的空白"}, {"type": "paragraph", "text": "參訪後，這裡會逐步加入實際觀察、照片與相關手記。"}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000111','en','Chung Tai Chan Monastery','One of four places to pause, observe and understand.',true,'[{"type": "paragraph", "text": "This is one of the four main stops on the Taiwan Four Mountains Route. On my first visit, I hope to take time to observe how people live out their beliefs in everyday life."}, {"type": "heading", "text": "Before visiting"}, {"type": "paragraph", "text": "Transport details, opening times and visiting arrangements are still being checked. Consult official announcements before departure. Any volunteering must be arranged in advance."}, {"type": "heading", "text": "Room for the journey"}, {"type": "paragraph", "text": "Observations, photographs and journal entries will be added after the visit."}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostPlace"("PostID","PlaceID") VALUES('12700000-0000-4000-8000-000000000111','12700000-0000-4000-8000-000000000002') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Post"("PostID","Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder","Revision","CreatedAt","UpdatedAt") VALUES('12700000-0000-4000-8000-000000000112','fo-guang','mountains','published',NULL,NULL,NULL,112,1,'2026-09-21T00:00:00Z','2026-09-21T00:00:00Z') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000112','zh','佛光山','四山之一・停留、觀察，慢慢理解。',true,'[{"type": "paragraph", "text": "這裡是台灣四山之路的四個主要到訪點之一。第一次的旅行，希望留下一段從容的停留，看看人們如何在日常中實踐信念。"}, {"type": "heading", "text": "參訪前"}, {"type": "paragraph", "text": "詳細交通、開放時段與參訪規定尚待查核整理，請以道場官方公告為準。若希望參與服務，須事先聯繫確認。"}, {"type": "heading", "text": "留給旅程的空白"}, {"type": "paragraph", "text": "參訪後，這裡會逐步加入實際觀察、照片與相關手記。"}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000112','en','Fo Guang Shan','One of four places to pause, observe and understand.',true,'[{"type": "paragraph", "text": "This is one of the four main stops on the Taiwan Four Mountains Route. On my first visit, I hope to take time to observe how people live out their beliefs in everyday life."}, {"type": "heading", "text": "Before visiting"}, {"type": "paragraph", "text": "Transport details, opening times and visiting arrangements are still being checked. Consult official announcements before departure. Any volunteering must be arranged in advance."}, {"type": "heading", "text": "Room for the journey"}, {"type": "paragraph", "text": "Observations, photographs and journal entries will be added after the visit."}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostPlace"("PostID","PlaceID") VALUES('12700000-0000-4000-8000-000000000112','12700000-0000-4000-8000-000000000003') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Post"("PostID","Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder","Revision","CreatedAt","UpdatedAt") VALUES('12700000-0000-4000-8000-000000000113','jing-si','mountains','published',NULL,NULL,NULL,113,1,'2026-09-21T00:00:00Z','2026-09-21T00:00:00Z') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000113','zh','靜思精舍','四山之一・停留、觀察，慢慢理解。',true,'[{"type": "paragraph", "text": "這裡是台灣四山之路的四個主要到訪點之一。第一次的旅行，希望留下一段從容的停留，看看人們如何在日常中實踐信念。"}, {"type": "heading", "text": "參訪前"}, {"type": "paragraph", "text": "詳細交通、開放時段與參訪規定尚待查核整理，請以道場官方公告為準。若希望參與服務，須事先聯繫確認。"}, {"type": "heading", "text": "留給旅程的空白"}, {"type": "paragraph", "text": "參訪後，這裡會逐步加入實際觀察、照片與相關手記。"}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000113','en','Jing Si Abode','One of four places to pause, observe and understand.',true,'[{"type": "paragraph", "text": "This is one of the four main stops on the Taiwan Four Mountains Route. On my first visit, I hope to take time to observe how people live out their beliefs in everyday life."}, {"type": "heading", "text": "Before visiting"}, {"type": "paragraph", "text": "Transport details, opening times and visiting arrangements are still being checked. Consult official announcements before departure. Any volunteering must be arranged in advance."}, {"type": "heading", "text": "Room for the journey"}, {"type": "paragraph", "text": "Observations, photographs and journal entries will be added after the visit."}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostPlace"("PostID","PlaceID") VALUES('12700000-0000-4000-8000-000000000113','12700000-0000-4000-8000-000000000004') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Post"("PostID","Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder","Revision","CreatedAt","UpdatedAt") VALUES('12700000-0000-4000-8000-000000000120','journey-1','routes','published',NULL,NULL,NULL,120,1,'2026-09-21T00:00:00Z','2026-09-21T00:00:00Z') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000120','zh','靜思精舍—法鼓山','規劃中・搭車、步行，也為途中留一點時間。',true,'[{"type": "paragraph", "text": "這段連線表示兩個停留點之間的旅行方向，並非連續步道。實際轉乘、住宿與班次，將在確認後補上。"}, {"type": "paragraph", "text": "第一年暫以大都市市區為住宿基地，利用大眾運輸與步行前往道場。市區住宿是否更省時省力，將由實際旅程驗證。"}, {"type": "paragraph", "text": "此頁尚未提供已查核的交通方案，請勿直接作為乘車指引。"}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000120','en','Jing Si Abode — Dharma Drum Mountain','In planning · By public transport and on foot.',true,'[{"type": "paragraph", "text": "This connection describes the sequence between two stops, not a continuous walking trail. Transfers, accommodation and schedules will be added once confirmed."}, {"type": "paragraph", "text": "For the first year, the plan is to stay in city centres and reach the temples by public transport and on foot. The journey will help test how practical this approach is."}, {"type": "paragraph", "text": "No verified transport itinerary is provided here yet. Please do not use this page as a boarding guide."}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostRoute"("PostID","RouteID") VALUES('12700000-0000-4000-8000-000000000120','12700000-0000-4000-8000-000000000011') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Post"("PostID","Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder","Revision","CreatedAt","UpdatedAt") VALUES('12700000-0000-4000-8000-000000000121','journey-2','routes','published',NULL,NULL,NULL,121,1,'2026-09-21T00:00:00Z','2026-09-21T00:00:00Z') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000121','zh','法鼓山—中台禪寺','規劃中・搭車、步行，也為途中留一點時間。',true,'[{"type": "paragraph", "text": "這段連線表示兩個停留點之間的旅行方向，並非連續步道。實際轉乘、住宿與班次，將在確認後補上。"}, {"type": "paragraph", "text": "第一年暫以大都市市區為住宿基地，利用大眾運輸與步行前往道場。市區住宿是否更省時省力，將由實際旅程驗證。"}, {"type": "paragraph", "text": "此頁尚未提供已查核的交通方案，請勿直接作為乘車指引。"}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000121','en','Dharma Drum Mountain — Chung Tai Chan Monastery','In planning · By public transport and on foot.',true,'[{"type": "paragraph", "text": "This connection describes the sequence between two stops, not a continuous walking trail. Transfers, accommodation and schedules will be added once confirmed."}, {"type": "paragraph", "text": "For the first year, the plan is to stay in city centres and reach the temples by public transport and on foot. The journey will help test how practical this approach is."}, {"type": "paragraph", "text": "No verified transport itinerary is provided here yet. Please do not use this page as a boarding guide."}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostRoute"("PostID","RouteID") VALUES('12700000-0000-4000-8000-000000000121','12700000-0000-4000-8000-000000000012') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Post"("PostID","Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder","Revision","CreatedAt","UpdatedAt") VALUES('12700000-0000-4000-8000-000000000122','journey-3','routes','published',NULL,NULL,NULL,122,1,'2026-09-21T00:00:00Z','2026-09-21T00:00:00Z') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000122','zh','中台禪寺—佛光山','規劃中・搭車、步行，也為途中留一點時間。',true,'[{"type": "paragraph", "text": "這段連線表示兩個停留點之間的旅行方向，並非連續步道。實際轉乘、住宿與班次，將在確認後補上。"}, {"type": "paragraph", "text": "第一年暫以大都市市區為住宿基地，利用大眾運輸與步行前往道場。市區住宿是否更省時省力，將由實際旅程驗證。"}, {"type": "paragraph", "text": "此頁尚未提供已查核的交通方案，請勿直接作為乘車指引。"}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000122','en','Chung Tai Chan Monastery — Fo Guang Shan','In planning · By public transport and on foot.',true,'[{"type": "paragraph", "text": "This connection describes the sequence between two stops, not a continuous walking trail. Transfers, accommodation and schedules will be added once confirmed."}, {"type": "paragraph", "text": "For the first year, the plan is to stay in city centres and reach the temples by public transport and on foot. The journey will help test how practical this approach is."}, {"type": "paragraph", "text": "No verified transport itinerary is provided here yet. Please do not use this page as a boarding guide."}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostRoute"("PostID","RouteID") VALUES('12700000-0000-4000-8000-000000000122','12700000-0000-4000-8000-000000000013') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Post"("PostID","Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder","Revision","CreatedAt","UpdatedAt") VALUES('12700000-0000-4000-8000-000000000123','journey-4','routes','published',NULL,NULL,NULL,123,1,'2026-09-21T00:00:00Z','2026-09-21T00:00:00Z') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000123','zh','佛光山—靜思精舍','規劃中・搭車、步行，也為途中留一點時間。',true,'[{"type": "paragraph", "text": "這段連線表示兩個停留點之間的旅行方向，並非連續步道。實際轉乘、住宿與班次，將在確認後補上。"}, {"type": "paragraph", "text": "第一年暫以大都市市區為住宿基地，利用大眾運輸與步行前往道場。市區住宿是否更省時省力，將由實際旅程驗證。"}, {"type": "paragraph", "text": "此頁尚未提供已查核的交通方案，請勿直接作為乘車指引。"}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000123','en','Fo Guang Shan — Jing Si Abode','In planning · By public transport and on foot.',true,'[{"type": "paragraph", "text": "This connection describes the sequence between two stops, not a continuous walking trail. Transfers, accommodation and schedules will be added once confirmed."}, {"type": "paragraph", "text": "For the first year, the plan is to stay in city centres and reach the temples by public transport and on foot. The journey will help test how practical this approach is."}, {"type": "paragraph", "text": "No verified transport itinerary is provided here yet. Please do not use this page as a boarding guide."}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostRoute"("PostID","RouteID") VALUES('12700000-0000-4000-8000-000000000123','12700000-0000-4000-8000-000000000014') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Post"("PostID","Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder","Revision","CreatedAt","UpdatedAt") VALUES('12700000-0000-4000-8000-000000000130','first-journey-2026','journal','published','12700000-0000-4000-8000-000000000020',NULL,NULL,130,1,'2026-09-21T00:00:00Z','2026-09-21T00:00:00Z') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000130','zh','2026・第一次走四山','預計十月或十一月，留五天四夜給台灣。',true,'[{"type": "paragraph", "text": "這趟旅程暫定於2026年10月或11月出發，安排五天四夜。確切日期、住宿與交通尚未決定。"}, {"type": "paragraph", "text": "第一年的想法，是以台北、台中、高雄、花蓮市區作為住宿基地的候選，清晨再搭大眾運輸前往四山。這些城市尚非已訂定的四晚住宿安排。"}, {"type": "paragraph", "text": "我想記下的不只是景點，還有候車、轉乘、步行與停留的感受。走完之後，再想下一年是否住得離四山更近一些。"}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000130','en','2026 · A first journey','Five days and four nights, planned for October or November.',true,'[{"type": "paragraph", "text": "The first journey is provisionally planned for October or November 2026, over five days and four nights. Dates, accommodation and transport have not yet been decided."}, {"type": "paragraph", "text": "Taipei, Taichung, Kaohsiung and Hualien city centres are being considered as overnight bases, with early public transport to the four stops. This is not yet a confirmed four-night accommodation plan."}, {"type": "paragraph", "text": "I want to record more than destinations: the waiting, transfers, walks and unhurried pauses. Afterwards, I can consider staying closer to the temples in a future year."}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Post"("PostID","Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder","Revision","CreatedAt","UpdatedAt") VALUES('12700000-0000-4000-8000-000000000140','before-departure','prepare','published',NULL,NULL,NULL,140,1,'2026-09-21T00:00:00Z','2026-09-21T00:00:00Z') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000140','zh','出發之前','準備一些，也為變化留一些空間。',true,'[{"type": "list", "text": "選擇起點、方向與預計天數\n確認各道場當日參訪規定\n查核班次、末班車與轉乘時間\n訂妥住宿，確認行李寄放方式\n準備步行用品、雨具與飲水\n若想參與服務，事先聯繫\n尊重他人，拍攝人物前先徵求同意"}, {"type": "paragraph", "text": "網站中的交通與住宿紀錄會標註查核日期或體驗日期；價格、班次與開放安排仍須在出發前再次確認。"}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000140','en','Before you leave','Make room for both preparation and change.',true,'[{"type": "list", "text": "Choose your starting point, direction and number of days\nCheck visiting arrangements for each stop\nVerify schedules, last departures and transfers\nBook accommodation and check luggage storage\nBring walking essentials, rain protection and water\nArrange any volunteering in advance\nAsk permission before photographing people"}, {"type": "paragraph", "text": "Transport and accommodation records will show when they were checked or experienced. Reconfirm prices, schedules and visiting arrangements before departure."}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127Post"("PostID","Slug","Category","Status","JourneyID","RecordDate","CheckedAt","SortOrder","Revision","CreatedAt","UpdatedAt") VALUES('12700000-0000-4000-8000-000000000150','annual-book','books','published',NULL,NULL,NULL,150,1,'2026-09-21T00:00:00Z','2026-09-21T00:00:00Z') ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000150','zh','一本可以帶上路的小書','A6・資訊與留白，留給每年的自己。',true,'[{"type": "paragraph", "text": "《台灣四山之路》規劃為A6小書，約64頁。從出發之前、四座名山、四段旅程，到回來之後，安排十章，留出書寫與回望的空間。"}, {"type": "paragraph", "text": "目前仍在編寫與設計中。先前封面以2027為示例年份，並非已出版版本。完成可分享的版本後，將於此提供資訊與檔案。"}]'::jsonb) ON CONFLICT DO NOTHING;
INSERT INTO p127_data."TblP127PostTranslation"("PostID","Language","Title","Summary","IsPublished","Blocks") VALUES('12700000-0000-4000-8000-000000000150','en','A small book for the road','A6 · Practical notes and room for your own words.',true,'[{"type": "paragraph", "text": "Taiwan Four Mountains Route is planned as an A6 book of about 64 pages, with ten chapters covering preparation, the four stops, four connecting journeys and reflections after returning. Space will be left for readers to write."}, {"type": "paragraph", "text": "Writing and design are in progress. The cover concept used 2027 as an example year; it is not a published edition. Information and files will be added when a shareable version is ready."}]'::jsonb) ON CONFLICT DO NOTHING;

COMMIT;
