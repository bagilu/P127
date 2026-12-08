-- P127 V0.5 candidate integration test. STAGING ONLY.
-- Requires two existing non-editor auth users and one active P127 editor.
-- Replace the three UUID placeholders. Runs in a transaction and rolls back.
BEGIN;
SELECT set_config('p127.qa.reader_a','00000000-0000-0000-0000-000000000001',true);
SELECT set_config('p127.qa.reader_b','00000000-0000-0000-0000-000000000002',true);
SELECT set_config('p127.qa.editor','00000000-0000-0000-0000-000000000003',true);
DO $$
DECLARE a uuid:=current_setting('p127.qa.reader_a')::uuid; b uuid:=current_setting('p127.qa.reader_b')::uuid; e uuid:=current_setting('p127.qa.editor')::uuid;
BEGIN
 IF a=b OR a=e OR b=e OR (SELECT count(*) FROM auth.users WHERE id IN(a,b,e))<>3 THEN RAISE EXCEPTION 'Configure three distinct existing test users'; END IF;
 IF EXISTS(SELECT 1 FROM p127_data."TblP127Editor" WHERE "UserID" IN(a,b) AND "IsActive") OR NOT EXISTS(SELECT 1 FROM p127_data."TblP127Editor" WHERE "UserID"=e AND "IsActive") THEN RAISE EXCEPTION 'Invalid test roles'; END IF;
 IF has_table_privilege('authenticated','p127_data."TblP127Submission"','SELECT') OR has_table_privilege('anon','p127_data."TblP127Submission"','SELECT') OR has_function_privilege('anon','public."P127SaveSubmission"(uuid,integer,text,text,text,uuid[],date)','EXECUTE') THEN RAISE EXCEPTION 'Unexpected grants'; END IF;
END $$;
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub',current_setting('p127.qa.reader_a'),true);
SELECT set_config('request.jwt.claims',json_build_object('sub',current_setting('p127.qa.reader_a'),'role','authenticated')::text,true);
SELECT set_config('p127.qa.id',public."P127SaveSubmission"(NULL,NULL,'ja','QA test','first version','{}',NULL)::text,true);
SELECT public."P127SubmitSubmission"(current_setting('p127.qa.id')::uuid,1);
SELECT set_config('request.jwt.claim.sub',current_setting('p127.qa.reader_b'),true);
SELECT set_config('request.jwt.claims',json_build_object('sub',current_setting('p127.qa.reader_b'),'role','authenticated')::text,true);
DO $$
DECLARE sid uuid:=current_setting('p127.qa.id')::uuid;
BEGIN
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(public."P127MySubmissions"()) x WHERE x->>'SubmissionID'=sid::text) THEN RAISE EXCEPTION 'QA: ownership leak'; END IF;
 BEGIN PERFORM public."P127MyReviewHistory"(sid); RAISE EXCEPTION 'QA: review leak'; EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'P127: unavailable' THEN RAISE; END IF; END;
 BEGIN PERFORM public."P127ReviewSubmission"(sid,1,'approved',''); RAISE EXCEPTION 'QA: unauthorized approval'; EXCEPTION WHEN raise_exception THEN IF SQLERRM<>'P127: editor required' THEN RAISE; END IF; END;
END $$;
SELECT set_config('request.jwt.claim.sub',current_setting('p127.qa.editor'),true);
SELECT set_config('request.jwt.claims',json_build_object('sub',current_setting('p127.qa.editor'),'role','authenticated')::text,true);
SELECT public."P127ReviewSubmission"(current_setting('p127.qa.id')::uuid,1,'approved','');
SELECT set_config('request.jwt.claim.sub',current_setting('p127.qa.reader_a'),true);
SELECT set_config('request.jwt.claims',json_build_object('sub',current_setting('p127.qa.reader_a'),'role','authenticated')::text,true);
SELECT public."P127SaveSubmission"(current_setting('p127.qa.id')::uuid,1,'ja','QA test revised','second version','{}',NULL);
SELECT public."P127SubmitSubmission"(current_setting('p127.qa.id')::uuid,2);
RESET ROLE;
DO $$
DECLARE sid uuid:=current_setting('p127.qa.id')::uuid; pid uuid;
BEGIN
 SELECT "PostID" INTO pid FROM p127_data."TblP127Submission" WHERE "SubmissionID"=sid;
 IF NOT EXISTS(SELECT 1 FROM p127_data."TblP127PostTranslation" WHERE "PostID"=pid AND "Language"='ja' AND "Title"='QA test' AND "IsPublished") THEN RAISE EXCEPTION 'QA: published snapshot changed before review'; END IF;
END $$;
ROLLBACK;
