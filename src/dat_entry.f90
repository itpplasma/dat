module dat_entry
    !! The description of a run: a JSON object whose members keep their order
    !! and their text, so that fields written by other programs survive.
    use fortstd_json_build, only: json_escape_string
    use fortstd_json_parse, only: json_parser_t, json_event_t, &
        json_parser_init_strict, json_parser_next, JSON_OBJECT_START, &
        JSON_OBJECT_END, JSON_ARRAY_START, JSON_ARRAY_END, JSON_KEY, &
        JSON_STRING, JSON_ERROR, JSON_END_OF_INPUT
    implicit none
    private

    type :: member_t
        character(len=:), allocatable :: name
        character(len=:), allocatable :: value
    end type member_t

    type, public :: entry_t
        type(member_t), allocatable :: members(:)
    end type entry_t

    public :: entry_parse, entry_to_text, entry_has, entry_value, entry_text
    public :: entry_set, entry_remove, entry_set_field, entry_remove_field
    public :: json_quote

contains

    function json_quote(text) result(quoted)
        character(len=*), intent(in) :: text
        character(len=:), allocatable :: quoted

        quoted = '"'//json_escape_string(text)//'"'
    end function json_quote

    subroutine entry_parse(text, entry, ok)
        character(len=*), intent(in) :: text
        type(entry_t), intent(out) :: entry
        logical, intent(out) :: ok
        type(json_parser_t) :: parser
        type(json_event_t) :: event
        character(len=:), allocatable :: name
        integer :: depth, first

        ok = .false.
        allocate (entry%members(0))
        name = ''
        depth = 0
        first = 0
        call json_parser_init_strict(parser, text)
        call json_parser_next(parser, event)
        if (event%event_type /= JSON_OBJECT_START) return
        do
            call json_parser_next(parser, event)
            select case (event%event_type)
            case (JSON_ERROR)
                return
            case (JSON_END_OF_INPUT)
                ok = .true.
                return
            case (JSON_KEY)
                if (depth > 0) cycle
                name = event%string_val
                if (entry_has(entry, name)) return
            case (JSON_OBJECT_START, JSON_ARRAY_START)
                if (depth == 0) first = event%raw_start
                depth = depth + 1
            case (JSON_OBJECT_END, JSON_ARRAY_END)
                depth = depth - 1
                if (depth == 0) call entry_set(entry, name, &
                    text(first:event%raw_end))
            case default
                if (depth == 0) call entry_set(entry, name, &
                    text(event%raw_start:event%raw_end))
            end select
        end do
    end subroutine entry_parse

    recursive function entry_to_text(entry, indent) result(text)
        type(entry_t), intent(in) :: entry
        integer, intent(in), optional :: indent
        character(len=:), allocatable :: text
        type(entry_t) :: nested
        integer :: i, level
        logical :: is_object

        level = 2
        if (present(indent)) level = indent + 2
        text = '{'
        do i = 1, size(entry%members)
            if (i > 1) text = text//','
            text = text//new_line('a')//repeat(' ', level)// &
                json_quote(entry%members(i)%name)//': '
            call entry_parse(entry%members(i)%value, nested, is_object)
            if (is_object) then
                text = text//entry_to_text(nested, level)
            else
                text = text//entry%members(i)%value
            end if
        end do
        if (size(entry%members) > 0) &
            text = text//new_line('a')//repeat(' ', level - 2)
        text = text//'}'
    end function entry_to_text

    integer function position(entry, name)
        type(entry_t), intent(in) :: entry
        character(len=*), intent(in) :: name
        integer :: i

        position = 0
        if (.not. allocated(entry%members)) return
        do i = 1, size(entry%members)
            if (len(entry%members(i)%name) /= len(name)) cycle
            if (entry%members(i)%name == name) position = i
        end do
    end function position

    logical function entry_has(entry, name)
        type(entry_t), intent(in) :: entry
        character(len=*), intent(in) :: name

        entry_has = position(entry, name) > 0
    end function entry_has

    !! The JSON text of a member, empty if it is absent.
    function entry_value(entry, name) result(value)
        type(entry_t), intent(in) :: entry
        character(len=*), intent(in) :: name
        character(len=:), allocatable :: value
        integer :: i

        value = ''
        i = position(entry, name)
        if (i > 0) value = entry%members(i)%value
    end function entry_value

    !! The content of a string member, empty if it is absent or no string.
    function entry_text(entry, name) result(text)
        type(entry_t), intent(in) :: entry
        character(len=*), intent(in) :: name
        character(len=:), allocatable :: text
        type(json_parser_t) :: parser
        type(json_event_t) :: event

        text = ''
        if (.not. entry_has(entry, name)) return
        call json_parser_init_strict(parser, entry_value(entry, name))
        call json_parser_next(parser, event)
        if (event%event_type == JSON_STRING) text = event%string_val
    end function entry_text

    subroutine entry_set(entry, name, value)
        type(entry_t), intent(inout) :: entry
        character(len=*), intent(in) :: name, value
        type(member_t), allocatable :: grown(:)
        integer :: i, n

        i = position(entry, name)
        if (i > 0) then
            entry%members(i)%value = value
            return
        end if
        n = 0
        if (allocated(entry%members)) n = size(entry%members)
        allocate (grown(n + 1))
        do i = 1, n
            grown(i) = entry%members(i)
        end do
        grown(n + 1)%name = name
        grown(n + 1)%value = value
        call move_alloc(grown, entry%members)
    end subroutine entry_set

    subroutine entry_remove(entry, name)
        type(entry_t), intent(inout) :: entry
        character(len=*), intent(in) :: name
        type(member_t), allocatable :: kept(:)
        integer :: i, j, gone

        gone = position(entry, name)
        if (gone == 0) return
        allocate (kept(size(entry%members) - 1))
        j = 0
        do i = 1, size(entry%members)
            if (i == gone) cycle
            j = j + 1
            kept(j) = entry%members(i)
        end do
        call move_alloc(kept, entry%members)
    end subroutine entry_remove

    !! Set a field where eLabFTW looks for it, metadata.extra_fields, and as a
    !! plain member. Fails if another program stored something else there.
    subroutine entry_set_field(entry, name, value, ok)
        type(entry_t), intent(inout) :: entry
        character(len=*), intent(in) :: name, value
        logical, intent(out) :: ok
        type(entry_t) :: metadata, extra, field

        call open_fields(entry, metadata, extra, ok)
        if (.not. ok) return
        call entry_set(field, 'type', json_quote('text'))
        call entry_set(field, 'value', json_quote(value))
        call entry_set(extra, name, entry_to_text(field))
        call entry_set(metadata, 'extra_fields', entry_to_text(extra))
        call entry_set(entry, 'metadata', entry_to_text(metadata))
        call entry_set(entry, name, json_quote(value))
    end subroutine entry_set_field

    subroutine entry_remove_field(entry, name, ok)
        type(entry_t), intent(inout) :: entry
        character(len=*), intent(in) :: name
        logical, intent(out) :: ok
        type(entry_t) :: metadata, extra

        call open_fields(entry, metadata, extra, ok)
        if (.not. ok) return
        call entry_remove(extra, name)
        call entry_set(metadata, 'extra_fields', entry_to_text(extra))
        call entry_set(entry, 'metadata', entry_to_text(metadata))
        call entry_remove(entry, name)
    end subroutine entry_remove_field

    subroutine open_fields(entry, metadata, extra, ok)
        type(entry_t), intent(in) :: entry
        type(entry_t), intent(out) :: metadata, extra
        logical, intent(out) :: ok

        call open_object(entry, 'metadata', metadata, ok)
        if (ok) call open_object(metadata, 'extra_fields', extra, ok)
    end subroutine open_fields

    subroutine open_object(entry, name, object, ok)
        type(entry_t), intent(in) :: entry
        character(len=*), intent(in) :: name
        type(entry_t), intent(out) :: object
        logical, intent(out) :: ok

        if (entry_has(entry, name)) then
            call entry_parse(entry_value(entry, name), object, ok)
        else
            call entry_parse('{}', object, ok)
        end if
    end subroutine open_object

end module dat_entry
