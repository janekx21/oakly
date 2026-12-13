module common

import msgpack
import std/num/int32
import zset

pub type to-backend
  CreateFile(f : file)
  CreateDir(d : dir)
  CreateRole(r : role)
  AddRoleToUser(v : user-has-role)
  RemoveRoleFromUser(v : user-has-role)
  GetFilesInDir(d : dir)
  AddPathRight( v : path-right )

pub type to-frontend
  FilesInDir(d : dir, value : list<file>)
  UserRoles( v : list<role> )


pub struct user
  name : string

pub struct role
  name : string

pub struct user-has-role
  user-name : string
  role-name : string

pub struct file
  path : path

pub struct dir
  path : path

pub struct path-right
  role-name : string
  path : path
  right : right

pub alias path = list<string>

pub type right
  Read
  Write

// ----------- Codecs and cmp functions -------------------------

  
pub val person/codec : codec<person> =
  // msgpack/r-3/record inferred type with namespace (uses overloading)
  record(Person)
    .field("name", string, name)
    .field("age",  int32,  age)
    .field("tags", list(string), tags)
    .finish

pub fun person/show(v : person) : string
  "Person("
    ++"name: "++v.name++", "
    ++"age: "++v.age.int.show++", "
    ++"tags: "++v.tags.show
    ++")"

pub fun cmp(a : person,b:person)
  a.name.cmp(b.name)


fun to-backend/matcher(fetchPersons, addPerson, s : to-backend) : value
  match s
    FetchPersons() -> fetchPersons()
    AddPerson(v) -> addPerson(v)

pub val to-backend/codec : codec<to-backend> =
  custom()
  .variant("FetchPersons", FetchPersons)
  .variant("AddPerson", AddPerson, person/codec)
  .finish



fun to-frontend/matcher(personsFetched, s : to-frontend) : value
  match s
    PersonsFetched(r) -> personsFetched(r)

pub val to-frontend/codec : codec<to-frontend> =
  custom(to-frontend/matcher)
  .variant("PersonsFetched", PersonsFetched, list(person/codec))
  .finish


pub fun zset/codec(?a/codec : codec<a> ) : codec<zset<a>>
  // list()
  // msgpack/r-3/record inferred type with namespace (uses overloading)
  record(Zset)
    .field("items", list(pair(a/codec, int)), items)
    .finish


