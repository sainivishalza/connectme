package chat

import (
	"context"

	"go.mongodb.org/mongo-driver/v2/bson"
)

// isDirect reports whether the conversation is a 1:1 match (not a merged
// group chat, where "once" would mean "once for whoever looks first").
func (s *Service) isDirect(ctx context.Context, matchID string) bool {
	var ok bool
	return s.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM matches WHERE id = $1::uuid)`, matchID).Scan(&ok) == nil && ok
}

// claimViewOnce lets the recipient open a view-once attachment. The first open
// stamps opened_at; a retry inside viewOnceRetry is allowed so a dropped
// connection does not cost the viewer the photo. Anything later, the sender,
// and expired messages get "not found".
func (s *Service) claimViewOnce(ctx context.Context, userID string, msg messageDoc) error {
	now := s.now().UTC()
	if msg.SenderID == userID || now.Sub(msg.CreatedAt) > viewOnceTTL {
		return ErrNotFound
	}
	res, err := s.messages.UpdateOne(ctx,
		bson.M{"_id": msg.ID, "opened_at": bson.M{"$exists": false}},
		bson.M{"$set": bson.M{"opened_at": now}})
	if err != nil {
		return err
	}
	if res.MatchedCount == 1 {
		return nil
	}
	var cur messageDoc
	if err := s.messages.FindOne(ctx, bson.M{"_id": msg.ID}).Decode(&cur); err != nil {
		return ErrNotFound
	}
	if cur.OpenedAt == nil || now.Sub(*cur.OpenedAt) > viewOnceRetry {
		return ErrNotFound
	}
	return nil
}

// sweepViewOnce deletes the attachment of every view-once message that was
// opened more than viewOnceRetry ago, or never opened within viewOnceTTL, and
// strips the message down to the fact that it existed: no media id, no key.
func (s *Service) sweepViewOnce(ctx context.Context) error {
	now := s.now().UTC()
	cur, err := s.messages.Find(ctx, bson.M{
		"view_once": true, "media_id": bson.M{"$exists": true, "$ne": ""},
		"$or": bson.A{
			bson.M{"opened_at": bson.M{"$lte": now.Add(-viewOnceRetry)}},
			bson.M{"opened_at": bson.M{"$exists": false}, "created_at": bson.M{"$lte": now.Add(-viewOnceTTL)}},
		}})
	if err != nil {
		return err
	}
	var due []messageDoc
	if err := cur.All(ctx, &due); err != nil {
		return err
	}
	for _, d := range due {
		if err := s.blobs.Delete(ctx, d.MediaID); err != nil {
			return err
		}
		if _, err := s.media.DeleteOne(ctx, bson.M{"_id": d.MediaID}); err != nil {
			return err
		}
		// Expired unopened: record that it can no longer be opened.
		if _, err := s.messages.UpdateOne(ctx, bson.M{"_id": d.ID, "opened_at": bson.M{"$exists": false}},
			bson.M{"$set": bson.M{"opened_at": now}}); err != nil {
			return err
		}
		if _, err := s.messages.UpdateOne(ctx, bson.M{"_id": d.ID},
			bson.M{"$set": bson.M{"ciphertext": ""}, "$unset": bson.M{"media_id": ""}}); err != nil {
			return err
		}
	}
	return nil
}
