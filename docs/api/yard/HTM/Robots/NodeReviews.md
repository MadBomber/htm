# Module HTM::Robots::NodeReviews <a id="module-HTM-Robots-NodeReviews"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/robots/node_reviews.rb |

How a team remembers which nodes it has reviewed: a timestamp under
metadata.robot_review.<team slug>, written without touching updated_at, so a
node comes back only when it changes afterwards. Mixed into Team; needs #slug.
