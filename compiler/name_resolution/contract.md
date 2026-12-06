# name_resolution

The step that answers one question: for every name the program writes, which class, function,
attribute, parameter or local holds it.

It is the step the old compiler calls discovery and resolution together, split apart. Everything after it
needs to know what is reachable, and reachability is only knowable once a name is answered.

## What it takes and answers

It takes the `SourceFile` of every class the `symbols` step read, and answers the `Model.ProgramModel` of `model/`:

- a `Model.Type` for every type written anywhere in the program,
- a `Model.ClassModel` for every class, and an instance of each generic class the program writes with type arguments,
- the class every function of every class answers, so a receiver that is a call of another class's
  function names its class,
- the class every generic call of every class names, so the builder lowers the call to the instance.

## The rule it follows

**Every time a generic or a type is found, it is monomorphised.**

A generic class is a file with a `generic $name` line. It is a template, not a class: nothing of it is
compiled until it is written with a type. So when the resolver finds a type that names a generic class,
it does not resolve the name and move on. It *mints an instance*: a copy of that class with its type
parameter bound to the type written at the use.

`List<Integer>` mints `List_of_Integer`. `List<List<Integer>>` mints `List_of_List_of_Integer`. The
instance is cached by its class and its arguments, so the same instantiation is made once however many
times it is written.

The instance's own types are then resolved with the substitution in place, and *that* finds more generic
classes, which are monomorphised in turn. The work is a queue, and it ends when no new instance is
minted.

**A generic class written in a call is monomorphised the same way.** `List<String>()` names the instance
`List_of_String`, and the resolver publishes that name, so the builder lowers the call to the instance
and the class the call answers is the instance too. The type `List<String>` names the same instance, and
the builder asks the resolver for that one too. The name is published per class, because a template body
writes the same call once and means a different instance in every instance of the template: the
`List<$element_type>()` of the `List` template names `List_of_String` in the instance `List_of_String`
and `List_of_Integer` in the instance `List_of_Integer`.

## The rules it hands to validators

- The count of types in `<>` against a class's `generic` lines: `validators/name_resolution/generic_arguments`.
- A type parameter with no `generic` line: `validators/name_resolution/codegen_line`.
- A member of a type that is not there: `validators/name_resolution/type_member`.
- A class's `enum`, `union` or `type` named plainly outside the class and the classes inside it, or through an
  outer class that does not declare it: `validators/name_resolution/class_member`. A plain name looks in the
  class's own declarations, then in those of each class around it (`Types.declared_in_an_outer_class`, a nested
  class of that name at a level winning), then in the root class `Spite`'s, and then for a class; it never looks
  in a sibling's declarations. Any class may name a union or a `type` through its class (D2320), and `Game.Job` for
  an enum of a folder's own file is that class's own.
- A union member that is a `type`, or another union, at the member's line: `validators/name_resolution/union_member`.
  Every error on a union member names the member's line, and the unions of a generic class are read once from its
  template after the classes are filled, so a union is checked even in a template nothing mints.
- A type that names nothing, `Symbol`, a removed form or a value known only at run time:
  `validators/name_resolution/unknown_type`.
- An attribute whose type is not written and not read from its value, naming the circle when it reads its own type:
  `validators/name_resolution/attribute_type`.
- What a template ranges over and which class it walks: `validators/name_resolution/template_range`.

Each rule is handed what the resolver found (the class file, the owners, the member, `null` when nothing was found)
and decides; the resolver never tests a rule's condition itself. Where a message names the function a line is in,
the rule takes a `Place` (`place.spite`), which finds that function only when a message is told.

A class name that reaches no file is collected and not reported yet (an issue labelled `architecture`).

## The two kinds of dependent type

A type written with two segments is a qualified class name when the first segment names a class, and a
dependent type when it does not:

- `Spite.Access` is the class `Access` nested in the class `Spite`.
- `member.class` is the class of the value named `member`, which is a parameter of the enclosing
  function.
- `$value_type.element_type` is the element type of the type bound to `$value_type`.

The old compiler decides the same way, by looking for the owner as a class and falling back to the
member reading.

A dependent type is resolved by finding the owner's type and then the member's type in it. The
associated types of the built-in generic classes are known without a file:

| class | member | is |
| --- | --- | --- |
| `List<T>` | `element_type` | `T` |
| `Dictionary<K, V>` | `key_type` | `K` |
| `Dictionary<K, V>` | `value_type` | `V` |
| `Symbol<T>` | `value_type` | `T` |

Any other member is found in the class's own declarations.

A member read on a type parameter is a codegen value: the original compiles a generic class once and
gives the type argument at run time, so `$value_type.key_type` is the key type of whatever the argument
is, and the compiler cannot know it while it reads. Such a member is a note, not an error, and the
member is answered when the class is compiled.

## The files

- `name_resolution.spite`: the entry, `NameResolution(symbols, folder, flags, written_flags, bare_flags)`; its `run` finds the
  types, mints the instances, resolves the signatures and answers the `Model.ProgramModel`, then hands what it found to the rules.
- `resolver.spite`: the entry of the work: it holds the state and the concerns, and `resolve` adds every class read and fills them.
  Its fields live in one object, `ResolutionState`, which every concern takes (never the `Resolver`, which would be a
  reference cycle); a concern never names one above it, and the `Resolver` makes them in this order.
- `resolution_state.spite`: the fields: the symbol table, the program being made, the classes waiting to be filled, the
  class being read and the line, and what a bound member and a function being read need.
- `same_members.spite`: a union or type with the same members as one already seen, so two names for one meaning stay one.
- `instances.spite`: the worklist of classes to fill and the generic instances minted for it: the name of an instance
  (`List_of_Integer`), the ones the compiler makes without a file (`Spite.Work`, a list, a dictionary of text) and the
  instance a constructor's arguments decide. It drains the worklist with a `Reading` made for the drain, so that
  `types` can ask for one; one loop drains it, each class in its turn (`ARCHITECTURE.md`, a class is filled once, in
  its turn).
- `declared_names.spite`: the enums, unions and types a class declares, read when the class joins the program, and
  the names of a template whose unions are checked.
- `types.spite`: a type as written to a type of the model: a path, a type parameter, a dependent member, a declared
  enum, union or type, and the arguments of a generic; and the rules about a class named wrongly, which it hands to the
  validators.
- `owners.spite`: for a function that takes a declaration of the class it walks, the owner of the declaration and the
  class of each value it reads, found from how the function uses it.
- `reading.spite`: a class file's declarations read into its class model (enums, unions, types, attributes, functions and
  their parameters), a template's functions specialised for the `Model.TemplateBinding` their caller builds, and the
  ranges a template's parameters write.
- `inference.spite`: the type of an expression written in a default or a constructor call, read without building it.
- `default_types.spite`: the type of an attribute whose type is not written, read from the signatures its default calls
  (constructors, functions' declared answers, other attributes, member and `[ ]` reads), and the circle when a default
  reads its own type; a markup setter whose parameter `names_an_attributes_type` takes the type read here.
- `place.spite`: where a message names a function, found only when a message is told.
