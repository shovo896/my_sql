SELECT table_name, column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'public'
ORDER BY table_name, ordinal_position;



ALTER TABLE tweets
    ADD COLUMN IF NOT EXISTS author_id INTEGER REFERENCES users (id) ON DELETE CASCADE;

ALTER TABLE tweets
    ADD COLUMN IF NOT EXISTS created_at TIMESTAMPTZ NOT NULL DEFAULT now();

ALTER TABLE tweets
    ALTER COLUMN id SET DEFAULT gen_random_uuid();

-- follows had wrong column names (follow_id / followeee_id) and uuid type.
-- Table is empty, so rebuild it once. (Guard = only if old broken column exists)
DO $$
BEGIN
    IF EXISTS (
        SELECT 1 FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'follows'
          AND column_name = 'followeee_id'
    ) THEN
        DROP TABLE follows;
    END IF;
END $$;

CREATE TABLE IF NOT EXISTS follows (
    id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    follower_id INTEGER NOT NULL REFERENCES users (id) ON DELETE CASCADE,  -- who follows
    followee_id INTEGER NOT NULL REFERENCES users (id) ON DELETE CASCADE,  -- who is followed
    UNIQUE (follower_id, followee_id),
    CHECK (follower_id <> followee_id)
);

-- likes: did not exist at all
CREATE TABLE IF NOT EXISTS likes (
    id        UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    author_id INTEGER NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    tweet_id  UUID    NOT NULL REFERENCES tweets (id) ON DELETE CASCADE,
    UNIQUE (author_id, tweet_id)
);


-- ---------- 2. Sample data ----------
INSERT INTO users (name, email)
VALUES ('karim', 'aaba@gmail.com'),
       ('cps',   'aaa@gmail.com')
ON CONFLICT (email) DO NOTHING;

SELECT * FROM users;

-- tweet id comes from DEFAULT gen_random_uuid(); author_id from users
-- (NOT EXISTS = running this script again will not duplicate rows)
INSERT INTO tweets (author_id, content, reply_count)
SELECT u.id, 'hello 2', 0
FROM users u
WHERE u.email = 'aaba@gmail.com'
  AND NOT EXISTS (
      SELECT 1 FROM tweets t WHERE t.author_id = u.id AND t.content = 'hello 2'
  );

INSERT INTO tweets (author_id, content, reply_count)
SELECT u.id, 'à¦à¦Ÿà¦¿ à¦†à¦®à¦¾à¦° à¦¨à¦¤à§à¦¨ tweet', 5
FROM users u
WHERE u.email = 'aaa@gmail.com'
  AND NOT EXISTS (
      SELECT 1 FROM tweets t WHERE t.author_id = u.id AND t.content = 'à¦à¦Ÿà¦¿ à¦†à¦®à¦¾à¦° à¦¨à¦¤à§à¦¨ tweet'
  );

SELECT * FROM tweets ORDER BY created_at;


-- ---------- 3. users + their tweets ----------
SELECT u.id, u.name, u.email, t.content, t.reply_count
FROM users u
LEFT JOIN tweets t ON t.author_id = u.id
ORDER BY u.id;


-- ---------- 4. tweet count per user ----------
SELECT u.id,
       u.name,
       COUNT(t.id) AS tweet_count
FROM users u
LEFT JOIN tweets t ON t.author_id = u.id
GROUP BY u.id, u.name
ORDER BY tweet_count DESC;


-- ---------- 5. Likes ----------
INSERT INTO likes (author_id, tweet_id)
SELECT u.id, t.id
FROM users u
JOIN tweets t ON t.author_id = u.id
WHERE u.email = 'aaa@gmail.com'
LIMIT 1
ON CONFLICT DO NOTHING;

SELECT l.id, u.name AS liked_by, t.content
FROM likes l
JOIN users  u ON u.id = l.author_id
JOIN tweets t ON t.id = l.tweet_id;

-- users who have liked something
SELECT *
FROM users u
WHERE u.id IN (SELECT l.author_id FROM likes l);


-- ---------- 6. Follows ----------
INSERT INTO follows (follower_id, followee_id)
SELECT a.id, b.id
FROM users a, users b
WHERE a.email = 'aaba@gmail.com'
  AND b.email = 'aaa@gmail.com'
ON CONFLICT DO NOTHING;

SELECT f.id, a.name AS follower, b.name AS followee
FROM follows f
JOIN users a ON a.id = f.follower_id
JOIN users b ON b.id = f.followee_id;


-- ---------- 7. Follower count per user (scalar subquery) ----------
SELECT u.id,
       u.name,
       (
           SELECT COUNT(*)
           FROM follows f
           WHERE f.followee_id = u.id
       ) AS followers_count
FROM users u
ORDER BY u.id;


-- ---------- 8. Misc ----------
SELECT * FROM tweets ORDER BY created_at DESC LIMIT 5;

SELECT * FROM tweets
WHERE content ILIKE '%tweet%';


-- ---------- 9. Final check: everything ----------
SELECT * FROM users;
SELECT * FROM tweets;
SELECT * FROM likes;
SELECT * FROM follows;


BEGIN;

-- likes by that user
DELETE FROM likes
WHERE author_id = (SELECT id FROM users WHERE email = 'aaa@gmail.com');

-- FIX: 'following_id' does not exist -> the real column is 'followee_id'
DELETE FROM follows
WHERE follower_id = (SELECT id FROM users WHERE email = 'aaa@gmail.com')
   OR followee_id  = (SELECT id FROM users WHERE email = 'aaa@gmail.com');

-- that user's tweets
DELETE FROM tweets
WHERE author_id = (SELECT id FROM users WHERE email = 'aaa@gmail.com');

-- the user itself
DELETE FROM users
WHERE email = 'aaa@gmail.com';


COMMIT;

-- ---------- 11. Insert a like (valid form) ----------
-- FIX: old "insert into likes (id, author_id, tweet_id);" had no VALUES.
-- id has DEFAULT gen_random_uuid(), so it can be omitted.
BEGIN;

INSERT INTO likes (author_id, tweet_id)
VALUES (
    (SELECT id FROM users  ORDER BY id LIMIT 1),
    (SELECT id FROM tweets ORDER BY created_at LIMIT 1)
);

SELECT * FROM likes;

COMMIT;


-- ---------- 12. users + likes (INNER JOIN) ----------
-- FIX: this SELECT had NO semicolon, so the next statement got glued on
--      -> "syntax error at or near create".
SELECT u.id, u.name, u.email, l.tweet_id
FROM users u
INNER JOIN likes l ON l.author_id = u.id;

-- If you want the email filter: section 10 DELETED 'aaa@gmail.com',
-- so filtering by it returns 0 rows. Use the surviving user instead:
SELECT u.id, u.name, u.email, l.tweet_id
FROM users u
INNER JOIN likes l ON l.author_id = u.id
WHERE u.email = 'aaba@gmail.com';


-- ---------- 13. Index on tweets.author_id ----------
-- FIX: it was written twice with the same name -> 2nd run fails with
--      "relation idx_tweets_authorid already exists".
CREATE INDEX IF NOT EXISTS idx_tweets_authorid
    ON tweets (author_id);


-- ---------- 14. EXPLAIN ----------
-- FIX: the old one was cut off ("explain select * from tweets t" and nothing).
EXPLAIN
SELECT *
FROM tweets t
WHERE t.author_id IS NOT NULL;
