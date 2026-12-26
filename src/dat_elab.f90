module dat_elab
    !! Optional entries in the laboratory notebook eLabFTW, API version 2,
    !! through the program curl.
    use dat_entry, only: entry_t, entry_has, entry_set, entry_text, entry_value, &
        json_quote
    use dat_place, only: write_text
    use fx_cache_fs, only: cache_unlink
    use fx_proc, only: proc_exec, proc_result_t, proc_tmpfile
    implicit none
    private

    integer, parameter :: ARG_LEN = 4096

    public :: elab_configured, elab_create, elab_update

contains

    logical function elab_configured()
        elab_configured = len(variable('ELAB_URL')) > 0
        if (elab_configured) elab_configured = len(variable('ELAB_KEY')) > 0
    end function elab_configured

    !! Create an experiment and note its number as id in the entry.
    subroutine elab_create(entry, error)
        type(entry_t), intent(inout) :: entry
        character(len=:), allocatable, intent(out) :: error
        character(len=:), allocatable :: answer, number

        call request('POST', '/experiments', '{"title": '// &
            json_quote(entry_text(entry, 'title'))//'}', answer, error)
        if (len(error) > 0) return
        number = created_number(answer)
        if (len(number) == 0) then
            error = 'eLabFTW did not name the new experiment'
            return
        end if
        call entry_set(entry, 'id', number)
    end subroutine elab_create

    !! Send title and fields. Fields of others in the notebook stay.
    subroutine elab_update(entry, error)
        type(entry_t), intent(in) :: entry
        character(len=:), allocatable, intent(out) :: error
        character(len=:), allocatable :: answer, metadata

        metadata = '{}'
        if (entry_has(entry, 'metadata')) metadata = entry_value(entry, 'metadata')
        call request('PATCH', '/experiments/'//entry_value(entry, 'id'), &
            '{"title": '//json_quote(entry_text(entry, 'title'))// &
            ', "metadatamerge": '//metadata//'}', answer, error)
    end subroutine elab_update

    subroutine request(method, path, body, answer, error)
        character(len=*), intent(in) :: method, path, body
        character(len=:), allocatable, intent(out) :: answer, error
        type(proc_result_t) :: result
        character(len=:), allocatable :: config, data
        character(len=ARG_LEN) :: argv(3)
        character(len=*), parameter :: NL = new_line('a')
        integer :: cleanup

        answer = ''
        call proc_tmpfile('/tmp/dat-', data)
        call write_text(data, body, error)
        if (len(error) > 0) return
        ! Other users see the arguments of a program, so the key goes through a
        ! file that only the owner can read.
        call proc_tmpfile('/tmp/dat-', config)
        call write_text(config, &
            'url = '//curl_quote(variable('ELAB_URL')//'/api/v2'//path)//NL// &
            'request = "'//method//'"'//NL// &
            'header = '//curl_quote('Authorization: '//variable('ELAB_KEY'))//NL// &
            'header = "Content-Type: application/json"'//NL// &
            'data-binary = '//curl_quote('@'//data)//NL// &
            'include'//NL//'silent'//NL//'show-error'//NL//'fail'//NL// &
            'max-time = 60'//NL, error)
        if (len(error) == 0) then
            argv(1) = 'curl'
            argv(2) = '--config'
            argv(3) = config
            call proc_exec(argv, size(argv), result)
            if (result%exit_code == 0) then
                answer = result%stdout_text
            else if (result%exit_code == 127) then
                error = 'curl is not installed'
            else
                error = 'eLabFTW did not accept the request: '// &
                    first_line(result%stderr_text)
            end if
        end if
        call cache_unlink(config, cleanup)
        call cache_unlink(data, cleanup)
    end subroutine request

    !! The number at the end of the last Location header.
    function created_number(answer) result(number)
        character(len=*), intent(in) :: answer
        character(len=:), allocatable :: number, line
        character(len=*), parameter :: HEADER = 'location:'
        integer :: at, i, length

        number = ''
        at = 1
        do while (at <= len(answer))
            length = index(answer(at:), new_line('a')) - 1
            if (length < 0) length = len(answer) - at + 1
            line = answer(at:at + length - 1)
            at = at + length + 1
            if (len(line) < len(HEADER)) cycle
            if (lower(line(:len(HEADER))) /= HEADER) cycle
            i = len(line)
            do while (index('/ '//achar(13), line(i:i)) > 0)
                i = i - 1
            end do
            line = line(:i)
            line = line(index(line, '/', back=.true.) + 1:)
            number = ''
            if (verify(line, '0123456789') == 0) number = line
        end do
    end function created_number

    pure function lower(text) result(small)
        character(len=*), intent(in) :: text
        character(len=len(text)) :: small
        integer :: i

        small = text
        do i = 1, len(text)
            if (text(i:i) >= 'A' .and. text(i:i) <= 'Z') &
                small(i:i) = achar(iachar(text(i:i)) + 32)
        end do
    end function lower

    pure function first_line(text) result(line)
        character(len=*), intent(in) :: text
        character(len=:), allocatable :: line

        line = text(:scan(text//new_line('a'), new_line('a')) - 1)
    end function first_line

    pure function curl_quote(text) result(quoted)
        character(len=*), intent(in) :: text
        character(len=:), allocatable :: quoted
        integer :: i

        quoted = '"'
        do i = 1, len(text)
            if (index('"\', text(i:i)) > 0) quoted = quoted//'\'
            quoted = quoted//text(i:i)
        end do
        quoted = quoted//'"'
    end function curl_quote

    function variable(name) result(value)
        character(len=*), intent(in) :: name
        character(len=:), allocatable :: value
        integer :: length, status

        call get_environment_variable(name, length=length, status=status)
        if (status /= 0) length = 0
        allocate (character(len=length) :: value)
        if (length > 0) call get_environment_variable(name, value)
        if (len(value) == 0) return
        if (value(len(value):) == '/') value = value(:len(value) - 1)
    end function variable

end module dat_elab
