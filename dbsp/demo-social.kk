import zset
import circuit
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


pub fun main() : console ()
  println("== circuit ==")

  with run
  val c = circuit()
  val (users, users-in) = c.input()
  val (friends, friends-in) = c.input()
  val (message, message-in) = c.input()

  val users-valid = users.filter(valid)
  val validation-errors = users.filter(fn (u) !u.valid).map(fn (u) Validation-error("User \'" ++ u.username ++ "\' is not valid")).integrate()

  val user-view = users-valid.integrate(user/cmp)
  val message-view = message.integrate(message/cmp)


  val friends-message-view = users-valid
    .join(friends, username, a-username, fn (u, f)  (u,f))
    .join(message, fn((_,f)) f.b-username, fn(m) m.creator, fn ((u,_),m) (u,m))
    .integrate()

  val next-message-id = message.aggregate-by(fn (_) 0, agg-count, fn (k,v) v).integrate()

  val send-message = fn(creator, content)
    val next-id = next-message-id.read.to-list.map(fst).head(99)
    println(next-message-id.read.show)
    message-in.push(of-keys([Message(next-id, creator, Nothing, content)]))
    c.step()
    
  val print-all = fn()
    println("  users: " ++ user-view.read.to-list.map(fst).show())
    println("  messages:\n" ++ message-view.read.to-list.map(fst).map(show).map("    " ++ _).join("\n"))
    println("  friend-messages: " ++ friends-message-view.read.to-list.map(fst).show())
    println("  errors: " ++ validation-errors.read.to-list.map(fst).show())
    println("")

  users-in.push(of-keys([User("Janek"), User("Lara")]))
  c.step()
  print-all()

  users-in.push(of-keys([User("jan123"), User("la13321")]))
  message-in.push(of-keys([Message(0, "Janek", Nothing, "Hallo Welt")]))
  message-in.push(of-keys([Message(1, "Lara", Nothing, "Wie gehts Leute?")]))
  friends-in.push(of-keys([Friend("Lara", "Janek")]))
  c.step()
  print-all()

  // Use case: As a user I want to see all messages from my friends
  
  val print-user-messages = fn(username': string)
    val x = friends-message-view.read.filter(fn (fm) fm.fst.username == username').to-list.map(fst)
    //      ^^^^^^^^^^^^^^^^^^^^      ^^^^
    //                  mat view      Adhoc query

    println("  " ++ username' ++ "s messages:")
    x.foreach fn((_,m))
      println("   " ++ m.creator ++ ": " ++ m.content)
    println("")
  print-user-messages("Janek")
  print-user-messages("Lara")

  
  message-in.push(of-keys([Message(2, "Janek", Nothing, "Was geht ab welt?")]))
  friends-in.push(of-keys([Friend("Janek", "Lara")]))
  c.step()


  print-user-messages("Janek")
  print-user-messages("Lara")


  send-message("Janek", "hi lara :)")
  send-message("Lara", "hi janek :>")

  print-user-messages("Janek")
  print-user-messages("Lara")

  print-all()
