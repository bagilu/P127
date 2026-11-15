-- P101 central platform administrator ONLY. Verified repository: bagilu/P127 (GitHub Pages).
-- Do not include in P127 automatic migrations.
INSERT INTO p101_analytics."TblP101AnalyticsProjects" (project_code,canonical_origin,enabled)
VALUES ('P127','https://bagilu.github.io',true)
ON CONFLICT (project_code) DO UPDATE SET canonical_origin=EXCLUDED.canonical_origin,enabled=EXCLUDED.enabled;
