import zset
import aggregate
import circuit-pure
import stream-pure

struct user(username : string)

struct message
  message-id : int
  creator    : string
  parent-id  : maybe<int>
  content    : string

struct friend(a-username : string, b-username : string)

struct validation-error
  message : string

fun user/cmp(a : user, b : user) : order
  cmp(a.username, b.username)

fun message/cmp(a : message, b : message) : order
  cmp(a.message-id, b.message-id).andthen(fn() cmp(a.creator, b.creator)).andthen(fn() cmp(a.parent-id, b.parent-id)).andthen(fn() cmp(a.content, b.content))

fun friend/cmp(a : friend, b : friend) : order
  cmp(a.a-username, b.a-username)
  .andthen(fn() cmp(a.b-username, b.b-username))

fun validation-error/cmp(a : validation-error, b : validation-error) : order
  cmp(a.message, b.message)

fun user/show(u : user) : string
  "User(" ++ u.username ++ ")"

fun message/show(m : message) : string
  "Message(" ++ m.message-id.show ++ ", " ++ m.creator ++ ": " ++ m.content ++ ")"

fun validation-error/show(m : validation-error) : string
  "ValidationError(" ++ m.message ++ ")"

fun user/valid(user : user) : bool
  user.username.list.all(is-alpha)

// ---------------------------------------------------------------------------
// Named input and output of the circuit
// ---------------------------------------------------------------------------

// The deltas pushed into the circuit in one step.
struct inputs
  users    : zset<user>
  friends  : zset<friend>
  messages : zset<message>

// The views we observe after each step (all of them are integrals).
struct outputs
  user-view       : zset<user>
  message-view    : zset<message>
  friend-messages : zset<(user,message)>
  errors          : zset<validation-error>
  next-message-id : zset<int>

fun users-in(u : zset<user>) : inputs
  Inputs(u, zset/empty(), zset/empty())

fun messages-in(m : zset<message>) : inputs
  Inputs(zset/empty(), zset/empty(), m)

// ---------------------------------------------------------------------------
// The circuit
// ---------------------------------------------------------------------------

fun app(i : stream-pure/stream<inputs,inputs>) : stream-pure/stream<inputs,outputs>
  val new-users    = i.pick(users)
  val new-friends  = i.pick(friends)
  val new-messages = i.pick(messages)

  val ok-users = new-users.filter(valid)

  val errors = new-users
    .filter(fn(u) !u.valid)
    .map(fn(u) Validation-error("User '" ++ u.username ++ "' is not valid"))
    .integrate()

  val friend-messages = ok-users
    .join(new-friends, username, a-username)
    .join(new-messages, fn((_, f)) f.b-username, creator)
    .map(fn(((u, _), m)) (u, m))
    .integrate()

  zip5( ok-users.integrate(), new-messages.integrate(), friend-messages
      , errors, new-messages.count().integrate(), Outputs )

// ---------------------------------------------------------------------------
// Helpers: state is passed in and returned, nothing is mutated
// ---------------------------------------------------------------------------

fun send-message( r : running<inputs,outputs>, o : outputs, creator : string, content : string )
                : console (running<inputs,outputs>, outputs)
  val next-id = o.next-message-id.to-list.map(fst).head(99)
  println(o.next-message-id.show)
  step(r, messages-in(of-keys([Message(next-id, creator, Nothing, content)])))

fun print-all(o : outputs) : console ()
  println("  users: " ++ o.user-view.to-list.map(fst).show())
  println("  messages:\n" ++ o.message-view.to-list.map(fst).map(fn(m : message) "    " ++ m.show).join("\n"))
  println("  friend-messages: " ++ o.friend-messages.to-list.map(fst).show())
  println("  errors: " ++ o.errors.to-list.map(fst).show())
  println("")

// Use case: As a user I want to see all messages from my friends
fun print-user-messages(o : outputs, username' : string) : console ()
  // mat view: o.friend-messages      ad-hoc query: the filter
  val x = zset/filter(o.friend-messages, fn(fm : (user,message)) fm.fst.username == username').to-list.map(fst)
  println("  " ++ username' ++ "s messages:")
  x.foreach(fn(p : (user,message)) println("   " ++ p.snd.creator ++ ": " ++ p.snd.content))
  println("")

pub fun main() : console ()
  println("== circuit ==")

  val r0 = start(build(app))

  val (r1, o1) = step(r0, users-in(of-keys([User("Janek"), User("Lara")])))
  print-all(o1)

  val (r2, o2) = step(r1, Inputs(
    of-keys([User("jan123"), User("la13321")]),
    of-keys([Friend("Lara", "Janek")]),
    of-keys([Message(0, "Janek", Nothing, "Hallo Welt"), Message(1, "Lara", Nothing, "Wie gehts Leute?")])))
  print-all(o2)

  print-user-messages(o2, "Janek")
  print-user-messages(o2, "Lara")

  val (r3, o3) = step(r2, Inputs(
    zset/empty(),
    of-keys([Friend("Janek", "Lara")]),
    of-keys([Message(2, "Janek", Nothing, "Was geht ab welt?")])))

  print-user-messages(o3, "Janek")
  print-user-messages(o3, "Lara")

  val (r4, o4) = send-message(r3, o3, "Janek", "hi lara :)")
  val (_, o5)  = send-message(r4, o4, "Lara", "hi janek :>")

  print-user-messages(o5, "Janek")
  print-user-messages(o5, "Lara")

  print-all(o5)
