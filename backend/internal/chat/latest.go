package chat

import (
	"context"

	"go.mongodb.org/mongo-driver/v2/bson"
	"go.mongodb.org/mongo-driver/v2/mongo"
)

// Latest is the newest message someone else sent in one of the caller's
// conversations. It carries ids only: no ciphertext and no sender.
type Latest struct {
	MatchID   string `json:"match_id"`
	MessageID string `json:"message_id"`
	// Read is whether the message was marked read on the server. The app uses it
	// only until it has its own record of what was seen on the device.
	Read bool `json:"read"`
}

// Latest answers "what is new" for the chat list, one entry per conversation
// that has a message from somebody else. It writes nothing, so opening the list
// tells the sender nothing, whatever the read-receipt setting.
func (s *Service) Latest(ctx context.Context, userID string) ([]Latest, error) {
	ids, err := s.conversationIDs(ctx, userID)
	if err != nil {
		return nil, err
	}
	out := []Latest{}
	if len(ids) == 0 {
		return out, nil
	}
	cur, err := s.messages.Aggregate(ctx, mongo.Pipeline{
		{{Key: "$match", Value: bson.M{
			"match_id":  bson.M{"$in": ids},
			"sender_id": bson.M{"$ne": userID},
			"$or": bson.A{
				bson.M{"burn_at": bson.M{"$exists": false}},
				bson.M{"burn_at": bson.M{"$gt": s.now()}},
			},
		}}},
		{{Key: "$sort", Value: bson.D{{Key: "match_id", Value: 1}, {Key: "_id", Value: -1}}}},
		{{Key: "$group", Value: bson.M{
			"_id":     "$match_id",
			"message": bson.M{"$first": "$_id"},
			"read_at": bson.M{"$first": "$read_at"},
		}}},
	})
	if err != nil {
		return nil, err
	}
	var rows []struct {
		MatchID string         `bson:"_id"`
		Message bson.ObjectID  `bson:"message"`
		ReadAt  *bson.DateTime `bson:"read_at"`
	}
	if err := cur.All(ctx, &rows); err != nil {
		return nil, err
	}
	for _, r := range rows {
		out = append(out, Latest{MatchID: r.MatchID, MessageID: r.Message.Hex(), Read: r.ReadAt != nil})
	}
	return out, nil
}

// conversationIDs lists the conversations participant would let the user into.
func (s *Service) conversationIDs(ctx context.Context, userID string) ([]string, error) {
	rows, err := s.db.Query(ctx, `
		SELECT m.id::text
		  FROM matches m
		  JOIN users a ON a.id = m.user1_id JOIN users b ON b.id = m.user2_id
		 WHERE m.status = 'matched' AND $1::uuid IN (m.user1_id, m.user2_id)
		   AND (m.expires_at IS NULL OR m.expires_at > NOW())
		   AND NOT a.is_banned AND NOT b.is_banned
		UNION
		SELECT gm.id::text
		  FROM group_matches gm
		  JOIN group_members gmem ON gmem.group_id IN (gm.group_a, gm.group_b)
		  JOIN users u ON u.id = gmem.user_id
		 WHERE gm.status = 'matched' AND gmem.user_id = $1::uuid AND NOT u.is_banned`, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var ids []string
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}
