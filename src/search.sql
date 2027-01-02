-- Categories: commands (-1, typed queries only), bookmarks (-0.5, typed queries
-- only), current-window tabs (0), other-window tabs (1), the tab the user just
-- left (2), history (3), commands (4, empty query). ?5 caps the matches. ?4 and
-- ?6 say whether tabs are vertical and trails on, which names the commands that
-- switch them. The caller places its search suggestion after any leading
-- commands, so a typed query searches before opening a bookmark or switching
-- tabs.
WITH previous_tab AS (
  -- While typing, the tab the user just left is the one they least need found.
  SELECT tab_id AS id FROM tab_focus
  WHERE ?2 != '' AND window_id=?1 AND tab_id IS NOT ?3
  ORDER BY sequence DESC LIMIT 1
), tab_matches AS (
  SELECT 'tab-' || id AS result_id, title,
    'Switch to tab · ' || COALESCE(url, title) AS subtitle,
    'square.on.square' AS symbol, 'tab' AS action, url, id AS tab_id, window_id,
    CASE WHEN id IN (SELECT id FROM previous_tab) THEN 2
      WHEN window_id=?1 THEN 0 ELSE 1 END AS category, position, 0 AS recency
  FROM tabs
  WHERE origami_matches(?2,title,url) AND id IS NOT ?3
  ORDER BY category, position LIMIT ?5
), bookmark_labels AS (
  SELECT b.id, b.url, b.created_at,
    CASE WHEN g.title IS NULL THEN COALESCE(NULLIF(b.title,''), b.url)
      ELSE g.title || ' > ' || COALESCE(NULLIF(b.title,''), b.url) END AS title
  FROM bookmarks AS b LEFT JOIN bookmarks AS g ON g.id=b.parent_id
  WHERE ?2 != '' AND b.type='link'
), bookmark_matches AS MATERIALIZED (
  -- Typing a group's name finds its links. An open tab is offered instead.
  SELECT 'bookmark-' || id AS result_id, title, url AS subtitle,
    'bookmark' AS symbol, 'bookmark' AS action, url, NULL AS tab_id, NULL AS window_id,
    -0.5 AS category, 0 AS position,
    COALESCE((SELECT max(visited_at) FROM visits WHERE visits.url=bookmark_labels.url), created_at) AS recency
  FROM bookmark_labels
  WHERE origami_matches(?2,title,url) AND NOT EXISTS (SELECT 1 FROM tabs WHERE tabs.url=bookmark_labels.url)
  ORDER BY recency DESC LIMIT ?5
), budget AS MATERIALIZED (
  SELECT max(0, ?5 - (SELECT count(*) FROM tab_matches) - (SELECT count(*) FROM bookmark_matches)) AS n
), recent_visits AS MATERIALIZED (
  SELECT * FROM visits ORDER BY visited_at DESC,id DESC LIMIT 256
), recent_matches AS MATERIALIZED (
  SELECT 'history-' || v.id AS result_id, v.title, v.url AS subtitle,
    'clock' AS symbol, 'history' AS action, v.url, NULL AS tab_id, NULL AS window_id,
    3 AS category, 0 AS position, v.visited_at AS recency
  FROM recent_visits AS v
  WHERE origami_matches(?2,v.title,v.url) AND NOT origami_is_duck_ai_chat(v.url)
    AND v.id=(SELECT newest.id FROM visits AS newest WHERE newest.url=v.url
      ORDER BY newest.visited_at DESC, newest.id DESC LIMIT 1)
    AND NOT EXISTS (SELECT 1 FROM tabs WHERE tabs.url=v.url)
    AND NOT EXISTS (SELECT 1 FROM bookmark_matches AS b WHERE b.url=v.url)
  ORDER BY v.visited_at DESC, v.id DESC
  LIMIT (SELECT n FROM budget)
), history_matches AS (
  SELECT * FROM recent_matches
  WHERE (SELECT count(*) FROM recent_matches) >= (SELECT n FROM budget)
  UNION ALL
  SELECT * FROM (
  SELECT 'history-' || v.id AS result_id, v.title, v.url AS subtitle,
    'clock' AS symbol, 'history' AS action, v.url, NULL AS tab_id, NULL AS window_id,
    3 AS category, 0 AS position, v.visited_at AS recency
  FROM visits AS v NOT INDEXED
  WHERE (SELECT count(*) FROM recent_matches) < (SELECT n FROM budget)
    AND origami_matches(?2,v.title,v.url) AND NOT origami_is_duck_ai_chat(v.url)
    AND v.id=(SELECT newest.id FROM visits AS newest WHERE newest.url=v.url
      ORDER BY newest.visited_at DESC, newest.id DESC LIMIT 1)
    AND NOT EXISTS (SELECT 1 FROM tabs WHERE tabs.url=v.url)
    AND NOT EXISTS (SELECT 1 FROM bookmark_matches AS b WHERE b.url=v.url)
  ORDER BY v.visited_at DESC, v.id DESC
  LIMIT CASE WHEN (SELECT count(*) FROM recent_matches) < (SELECT n FROM budget)
    THEN (SELECT n FROM budget) ELSE 0 END
)
), command_labels AS (
  SELECT id, CASE WHEN id='toggleTabOrientation' AND ?4 THEN 'Switch to Horizontal Tabs'
    WHEN id='toggleTrails' AND ?6 THEN 'Turn Off Trails'
    WHEN id='bookmarkPage' AND EXISTS (SELECT 1 FROM bookmarks
      WHERE url=(SELECT url FROM tabs WHERE tabs.id=?3)) THEN 'Edit Bookmark'
    ELSE title END AS title,
    shortcut, symbol, rowid AS position
  FROM commands
), results AS (
  SELECT * FROM bookmark_matches
  UNION ALL
  SELECT * FROM tab_matches
  UNION ALL
  SELECT * FROM history_matches
  UNION ALL
  SELECT 'command-' || id, title, shortcut, symbol, id, NULL, NULL, NULL,
    CASE WHEN ?2 = '' THEN 4 ELSE -1 END, position, 0
  FROM command_labels
  WHERE origami_matches(?2,title,NULL)
)
SELECT result_id, title, subtitle, symbol, action, url, tab_id, window_id
FROM results ORDER BY category, recency DESC, position LIMIT ?5
