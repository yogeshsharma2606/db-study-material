// Lab 06 - MongoDB document modeling: embedding vs referencing.
// Run:  docker exec -it db-study-mongo mongosh studydb /tmp/modeling.js
// or paste into mongosh after `use studydb`.

// Clean slate
db.orders.drop();
db.authors.drop();
db.posts.drop();
db.comments.drop();

print("=== EMBEDDING: an order with its line items in ONE document ===");
// Read-together, one-to-few, child owned by parent -> embed.
db.orders.insertOne({
  _id: "order_1001",
  customer: { id: "c42", name: "Ann" },   // small snapshot for display
  items: [
    { sku: "PEN", qty: 2, price: 1.50 },
    { sku: "PAD", qty: 1, price: 3.00 }
  ],
  total: 6.00,
  status: "shipped"
});
// One read returns the whole order - no join needed:
printjson(db.orders.findOne({ _id: "order_1001" }));

// Updating a single document is atomic in MongoDB:
db.orders.updateOne({ _id: "order_1001" }, { $set: { status: "delivered" } });

print("\n=== REFERENCING: author shared across many posts -> reference by id ===");
db.authors.insertOne({ _id: "u7", name: "Ann", bio: "Writes about databases" });
db.posts.insertMany([
  { _id: "p1", author_id: "u7", title: "Indexing 101", body: "..." },
  { _id: "p2", author_id: "u7", title: "ACID vs BASE", body: "..." }
]);

// Application-side join via $lookup (the document equivalent of a SQL JOIN):
printjson(
  db.posts.aggregate([
    { $match: { _id: "p1" } },
    { $lookup: { from: "authors", localField: "author_id",
                 foreignField: "_id", as: "author" } }
  ]).toArray()
);

// "Posts by author" is a single indexed lookup:
db.posts.createIndex({ author_id: 1 });
printjson(db.posts.find({ author_id: "u7" }, { title: 1 }).toArray());

print("\n=== UNBOUNDED data -> DO NOT embed; reference instead ===");
// Comments can grow into the thousands -> separate collection referencing the post.
db.comments.insertMany([
  { post_id: "p1", user: "bob", text: "great!", at: new Date() },
  { post_id: "p1", user: "cyd", text: "thanks", at: new Date() }
]);
db.comments.createIndex({ post_id: 1, at: -1 });
printjson(db.comments.find({ post_id: "p1" }).sort({ at: -1 }).limit(5).toArray());

print("\n=== Denormalized snapshot drift ===");
// If we embedded author_name on posts, renaming the author requires updating copies.
// With referencing, the author name lives in ONE place (authors), so no drift.
db.authors.updateOne({ _id: "u7" }, { $set: { name: "Ann B." } });
printjson(db.authors.findOne({ _id: "u7" }));
