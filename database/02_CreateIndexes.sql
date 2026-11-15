BEGIN;
CREATE INDEX IF NOT EXISTS "idx_TblP127Post_Category" ON p127_data."TblP127Post"("Category","Status","SortOrder");
CREATE INDEX IF NOT EXISTS "idx_TblP127Post_Journey" ON p127_data."TblP127Post"("JourneyID");
CREATE INDEX IF NOT EXISTS "idx_TblP127Media_Post" ON p127_data."TblP127Media"("PostID");
CREATE INDEX IF NOT EXISTS "idx_TblP127PostPlace_Place" ON p127_data."TblP127PostPlace"("PlaceID");
CREATE INDEX IF NOT EXISTS "idx_TblP127PostRoute_Route" ON p127_data."TblP127PostRoute"("RouteID");
COMMIT;
