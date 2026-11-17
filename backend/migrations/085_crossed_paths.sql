-- Crossed paths: people who opted in, who were near each other in the same two-hour
-- window while the app was open, see each other for 48 hours.
--
-- path_optins holds one row per member who chose it. Having no row is the default and
-- means nothing about the member is stored; the row goes with the account.
CREATE TABLE path_optins (
  user_id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  since   TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- path_points is where an opted-in, Open-mode member's app was open and sent its
-- location: the grid cell (the same 0.01 degree cells, about 1.1 km, that the app never
-- locates anyone more precisely than) and the two-hour window. No exact position, no
-- time inside the window. The retention subject path_points deletes rows after 48 hours.
CREATE TABLE path_points (
  user_id      UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  cell_lat     INTEGER NOT NULL,
  cell_lng     INTEGER NOT NULL,
  window_start TIMESTAMPTZ NOT NULL,
  PRIMARY KEY (user_id, cell_lat, cell_lng, window_start)
);
CREATE INDEX idx_path_points_window ON path_points (window_start, cell_lat, cell_lng);
