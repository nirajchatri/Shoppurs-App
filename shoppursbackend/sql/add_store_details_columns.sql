-- MySQL-compatible store details columns for app_settings.
-- Run one statement at a time. Ignore error 1060 (Duplicate column name).

ALTER TABLE app_settings ADD COLUMN store_tagline VARCHAR(255) NULL;
ALTER TABLE app_settings ADD COLUMN delivering_time VARCHAR(64) NULL;
ALTER TABLE app_settings ADD COLUMN show_store_category TINYINT(1) NOT NULL DEFAULT 1;
ALTER TABLE app_settings ADD COLUMN show_store_subcategory TINYINT(1) NOT NULL DEFAULT 1;
ALTER TABLE app_settings ADD COLUMN show_store_brands TINYINT(1) NOT NULL DEFAULT 1;
ALTER TABLE app_settings ADD COLUMN show_store_advertisement TINYINT(1) NOT NULL DEFAULT 1;
ALTER TABLE app_settings ADD COLUMN show_store_details TINYINT(1) NOT NULL DEFAULT 1;
