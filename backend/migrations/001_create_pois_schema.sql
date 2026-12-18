-- Migration: 001_create_pois_schema.sql
-- Purpose: High-performance spatial POI table with PostGIS Geography + composite btree_gist indexing
-- Target latency: < 50ms Stage 1 candidate retrieval for Category Chips

CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS btree_gist;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE IF NOT EXISTS pois (
    id              TEXT PRIMARY KEY DEFAULT gen_random_uuid()::text,
    name            TEXT NOT NULL,
    category_id     VARCHAR(48) NOT NULL,
    coordinates     GEOGRAPHY(Point, 4326) NOT NULL,
    rating          NUMERIC(3, 2) NOT NULL DEFAULT 4.00 CHECK (rating >= 0.0 AND rating <= 5.0),
    review_count    INTEGER NOT NULL DEFAULT 0 CHECK (review_count >= 0),
    is_open         BOOLEAN NOT NULL DEFAULT TRUE,
    metadata        JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- B-Tree index on category_id for direct equality/IN filtering without text parsing
CREATE INDEX IF NOT EXISTS idx_pois_category_btree
    ON pois USING BTREE (category_id);

-- GIST spatial index on geography coordinates
CREATE INDEX IF NOT EXISTS idx_pois_coordinates_gist
    ON pois USING GIST (coordinates);

-- Composite GIST index (B-Tree category_id via btree_gist + Geography coordinates)
-- Enables single-index scan for: WHERE category_id = $1 AND ST_DWithin(coordinates, anchor, radius)
CREATE INDEX IF NOT EXISTS idx_pois_category_coordinates_composite_gist
    ON pois USING GIST (category_id, coordinates);

-- Geometry GIST index for ultra-fast 2D viewport bounding-box operator (&& ST_MakeEnvelope)
CREATE INDEX IF NOT EXISTS idx_pois_category_geom_bbox_gist
    ON pois USING GIST (category_id, (coordinates::geometry));

-- Optional GIN index on metadata JSONB for attribute inspection
CREATE INDEX IF NOT EXISTS idx_pois_metadata_gin
    ON pois USING GIN (metadata);

COMMENT ON TABLE pois IS 'Geospatial Points of Interest indexed for sub-50ms Category Chip retrieval.';
