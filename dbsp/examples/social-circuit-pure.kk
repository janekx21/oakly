import zset
import circuit-pure
import aggregate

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

fun ok(label : string, ok : bool) : console ()
  println((if ok then "ok   " else "FAIL ") ++ label)

// ---------------------------------------------------------------------------
// Comparators passed explicitly to the circuit-pure operators
// ---------------------------------------------------------------------------

fun str-cmp(a : string, b : string) : order
  cmp(a, b)

fun int-cmp(a : int, b : int) : order
  cmp(a, b)

fun cmp-user-friend(a : (user,friend), b : (user,friend)) : order
  user/cmp(a.fst, b.fst).andthen(fn() friend/cmp(a.snd, b.snd))

fun cmp-user-message(a : (user,message), b : (user,message)) : order
  user/cmp(a.fst, b.fst).andthen(fn() message/cmp(a.snd, b.snd))

// ---------------------------------------------------------------------------
// The single input / output of the circuit-pure
// ---------------------------------------------------------------------------

// The deltas pushed into the circuit-pure in one step.
struct inputs
  users    : zset<user>
  friends  : zset<friend>
  messages : zset<message>

// The values we observe after each step (all of them are integrals = views).
struct outputs
  user-view       : zset<user>
  message-view    : zset<message>
  friend-messages : zset<(user,message)>
  errors          : zset<validation-error>
  next-message-id : zset<int>

fun empty-inputs() : inputs
  Inputs(zset/empty(), zset/empty(), zset/empty())

fun in-users() : circuit<inputs, zset<user>>
  lift(fn(i : inputs) i.users)

fun in-friends() : circuit<inputs, zset<friend>>
  lift(fn(i : inputs) i.friends)

fun in-messages() : circuit<inputs, zset<message>>
  lift(fn(i : inputs) i.messages)

fun to-outputs( t : (zset<user>, (zset<message>, (zset<(user,message)>, (zset<validation-error>, zset<int>)))) ) : outputs
  match t
    (a, (b, (c, (d, e)))) -> Outputs(a, b, c, d, e)

// ---------------------------------------------------------------------------
// The circuit-pure
// ---------------------------------------------------------------------------

fun app() : circuit<inputs, outputs>
  val users-valid = in-users().compose(circuit-pure/filter(fn(u : user) u.valid))

  val errors = in-users()
    .compose(circuit-pure/filter(fn(u : user) !u.valid))
    .compose(circuit-pure/map(fn(u : user) Validation-error("User '" ++ u.username ++ "' is not valid"), validation-error/cmp))
    .compose(circuit-pure/integrate(validation-error/cmp))

  val user-view    = users-valid.compose(circuit-pure/integrate(user/cmp))
  val message-view = in-messages().compose(circuit-pure/integrate(message/cmp))

  // users join friends on username = a-username
  val join1 = circuit-pure/join( fn(u : user) u.username
                          , fn(f : friend) f.a-username
                          , fn(u : user, f : friend) (u, f)
                          , user/cmp, friend/cmp, str-cmp, cmp-user-friend )

  // (user, friend) join messages on friend.b-username = message.creator
  val join2 = circuit-pure/join( fn(p : (user,friend)) p.snd.b-username
                          , fn(m : message) m.creator
                          , fn(p : (user,friend), m : message) (p.fst, m)
                          , cmp-user-friend, message/cmp, str-cmp, cmp-user-message )

  // val friend-messages =
  //   fanout(users-valid, in-friends())
  //     .compose(join1)
  //     .fanout-with(in-messages())
  //     .compose(join2)
  //     .compose(circuit-pure/integrate(cmp-user-message))

  
  val first = fanout(users-valid, in-friends()).compose(join1)

  val friend-messages =
    fanout(first, in-messages())
      .compose(join2)
      .compose(circuit-pure/integrate(cmp-user-message))
  // number of messages so far
  val next-message-id = in-messages()
    .compose(circuit-pure/aggregate-by(fn(_ : message) 0, agg-count, fn(k, v) v, int-cmp, int-cmp))
    .compose(circuit-pure/integrate(int-cmp))

  val x = fanout(user-view, fanout(message-view, fanout(friend-messages, fanout(errors, next-message-id))))
    .compose(lift(to-outputs))
  x

// ---------------------------------------------------------------------------
// Helpers: state is passed in and returned, nothing is mutated
// ---------------------------------------------------------------------------

fun send-message( r : running<inputs,outputs>, o : outputs, creator : string, content : string )
                : console (running<inputs,outputs>, outputs)
  val next-id = o.next-message-id.to-list.map(fst).head(99)
  println(o.next-message-id.show)
  val msg = of-keys([Message(next-id, creator, Nothing, content)])
  circuit-pure/step(r, Inputs(zset/empty(), zset/empty(), msg))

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
  println("== circuit-pure ==")

  val r0 = circuit-pure/start(app())

  val (r1, o1) = circuit-pure/step(r0, Inputs(of-keys([User("Janek"), User("Lara")]), zset/empty(), zset/empty()))
  print-all(o1)

  val (r2, o2) = circuit-pure/step(r1, Inputs(
    of-keys([User("jan123"), User("la13321")]),
    of-keys([Friend("Lara", "Janek")]),
    of-keys([Message(0, "Janek", Nothing, "Hallo Welt"), Message(1, "Lara", Nothing, "Wie gehts Leute?")])))
  print-all(o2)

  print-user-messages(o2, "Janek")
  print-user-messages(o2, "Lara")

  val (r3, o3) = circuit-pure/step(r2, Inputs(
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
