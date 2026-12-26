program test_entry
    !! metadata.json and the eLabFTW client. Started under the name curl, this
    !! program plays the server: it notes the request and answers.
    use dat_test, only: remove_sandboxes, set_variable, make_link, new_sandbox, &
        dat, write_file, read_file, last_run
    use fortstd_test, only: test_suite_t, test_suite_init, test_assert, &
        test_assert_equal_int, test_assert_equal_str, test_suite_summary, &
        test_suite_exit
    use fx_cache_fs, only: cache_ensure_dir
    implicit none
    type(test_suite_t) :: s
    character(len=4096) :: name

    call get_command_argument(0, name)
    if (name(max(1, len_trim(name) - 3):) == 'curl') then
        call play_curl()
        stop
    end if
    call test_suite_init(s, 'entry')
    call foreign_fields()
    call message_parts()
    call unusable_metadata()
    call notebook()
    call remove_sandboxes()
    call test_suite_summary(s)
    call test_suite_exit(s)

contains

    logical function has(text)
        character(len=*), intent(in) :: text

        has = index(read_file('metadata.json'), text) > 0
    end function has

    subroutine foreign_fields()
        character(len=:), allocatable :: root

        root = new_sandbox('foreign')
        call write_file('metadata.json', '{"energy": 1.50e3, "list": [1, {"a": 2}],'// &
            ' "metadata": {"elabftw": {"x": 1}, "extra_fields": {"coil":'// &
            ' {"type": "number", "value": "3"}}}, "name": "a\"b\u00fc"}')
        call test_assert_equal_int(s, 0, dat('commit', '-m', 'run'), 'commit')
        call test_assert_equal_int(s, 0, dat('push'), 'push')
        call test_assert(s, has('"energy": 1.50e3'), 'number keeps its text')
        call test_assert(s, has('"list": [1, {"a": 2}]'), 'list')
        call test_assert(s, has('"name": "a\"b\u00fc"'), 'escaped text')
        call test_assert(s, has('"elabftw": {'), 'data of eLabFTW')
        call test_assert(s, has('"coil": {'), 'field of a code')
        call test_assert(s, has('"value": "finished"'), 'field status')
    end subroutine foreign_fields

    subroutine message_parts()
        character(len=:), allocatable :: root
        character(len=22) :: run
        character(len=*), parameter :: NL = new_line('a')

        root = new_sandbox('message')
        call test_assert_equal_int(s, 0, dat('commit', '-m', &
            ' Title "x" '//NL//NL//'line 1'//NL//'line 2'//NL), 'commit')
        call test_assert(s, has('"title": "Title \"x\""'), 'title')
        call test_assert(s, has('"message": "line 1\nline 2"'), 'body')
        call test_assert(s, has('"status": "running"'), 'status')
        run = last_run()
        call test_assert_equal_int(s, 0, dat('commit', '-m', 'New'), 'again')
        call test_assert_equal_str(s, run, last_run(), 'a running run keeps its name')
        call test_assert(s, has('"message": ""'), 'empty body')
    end subroutine message_parts

    subroutine unusable_metadata()
        character(len=:), allocatable :: root

        root = new_sandbox('unusable')
        call write_file('metadata.json', '{"a": 1')
        call test_assert_equal_int(s, 1, dat('commit', '-m', 'x'), 'broken JSON')
        call test_assert_equal_int(s, 1, dat('push'), 'push with broken JSON')
        call test_assert_equal_str(s, '{"a": 1', read_file('metadata.json'), &
            'broken JSON stays')
        call write_file('metadata.json', '{"metadata": "mine"}')
        call test_assert_equal_int(s, 1, dat('push'), 'other use of metadata')
        call test_assert_equal_str(s, '{"metadata": "mine"}', &
            read_file('metadata.json'), 'other use stays')
        call write_file('metadata.json', '{"run": "../../x"}')
        call test_assert_equal_int(s, 1, dat('push'), 'run name leaves the storage')
    end subroutine unusable_metadata

    subroutine notebook()
        character(len=:), allocatable :: root, log
        character(len=4096) :: path, own
        integer :: ierr
        character(len=*), parameter :: SECRET = 'key-"with\signs'

        root = new_sandbox('notebook')
        log = root//'/log'
        call get_environment_variable('PATH', path)
        call cache_ensure_dir(root//'/bin', ierr)
        call get_command_argument(0, own)
        call make_link('/proc/'//own_pid()//'/exe', root//'/bin/curl')
        call set_variable('PATH', root//'/bin:'//trim(path))
        call set_variable('DAT_TEST_LOG', log)
        call set_variable('ELAB_URL', 'https://notebook.example/')
        call set_variable('ELAB_KEY', SECRET)

        call test_assert_equal_int(s, 0, dat('commit', '-m', 'First'), 'commit')
        call test_assert(s, has('"id": 42'), 'number of the experiment')
        call sent('POST https://notebook.example/api/v2/experiments ', 1, 'create')
        call sent('PATCH https://notebook.example/api/v2/experiments/42 ', 1, &
            'update')
        call sent('Authorization: '//SECRET, 2, 'key in both requests')
        call sent('argument: '//SECRET, 0, 'key not among the arguments')
        call sent('"title": "First"', 2, 'title')
        call sent('"value": "running"', 1, 'status')
        call test_assert_equal_int(s, 0, dat('commit', '-m', 'Second'), 'reword')
        call sent('POST', 1, 'a running run keeps its experiment')
        call test_assert_equal_int(s, 0, dat('push'), 'push')
        call sent('"value": "finished"', 1, 'finished')
        call test_assert_equal_int(s, 0, dat('commit', '-m', 'Next'), 'next run')
        call sent('POST', 2, 'the next run gets a new experiment')

        call set_variable('DAT_TEST_FAIL', '1')
        call test_assert_equal_int(s, 0, dat('push'), 'push without notebook')
        call test_assert(s, has('"status": "finished"'), 'stored without notebook')
    end subroutine notebook

    subroutine sent(text, times, label)
        character(len=*), intent(in) :: text, label
        integer, intent(in) :: times
        character(len=:), allocatable :: log
        character(len=4096) :: path
        integer :: at, next, n

        call get_environment_variable('DAT_TEST_LOG', path)
        log = read_file(trim(path))
        n = 0
        at = 1
        do
            next = index(log(at:), text)
            if (next == 0) exit
            n = n + 1
            at = at + next + len(text) - 1
        end do
        call test_assert_equal_int(s, times, n, 'notebook: '//label)
    end subroutine sent

    function own_pid() result(text)
        use fx_proc, only: proc_pid
        character(len=:), allocatable :: text
        character(len=16) :: number

        write (number, '(i0)') proc_pid()
        text = trim(number)
    end function own_pid

    !! Append method, address, headers, body and arguments to the log.
    subroutine play_curl()
        character(len=4096) :: path, argument, value
        character(len=:), allocatable :: line, method, url, body
        integer :: unit, log, i, status

        call get_environment_variable('DAT_TEST_FAIL', value, status=status)
        if (status == 0) stop 22
        call get_environment_variable('DAT_TEST_LOG', path)
        open (newunit=log, file=trim(path), position='append')
        do i = 1, command_argument_count()
            call get_command_argument(i, argument)
            write (log, '(a)') 'argument: '//trim(argument)
        end do
        method = ''
        url = ''
        body = ''
        open (newunit=unit, file=trim(argument), status='old')
        do
            read (unit, '(a)', iostat=status) argument
            if (status /= 0) exit
            line = trim(argument)
            i = index(line, ' = "')
            if (i == 0) cycle
            value = unquoted(line(i + 4:len(line) - 1))
            select case (line(:i - 1))
            case ('url')
                url = trim(value)
            case ('request')
                method = trim(value)
            case ('header')
                write (log, '(a)') trim(value)
            case ('data-binary')
                body = read_file(trim(value(2:)))
            end select
        end do
        close (unit)
        write (log, '(a)') method//' '//url//' ', body
        close (log)
        if (method == 'POST') print '(a)', 'HTTP/2 201'//achar(13), &
            'location: '//url//'/42'//achar(13), achar(13)
    end subroutine play_curl

    function unquoted(text) result(plain)
        character(len=*), intent(in) :: text
        character(len=:), allocatable :: plain
        integer :: i

        plain = ''
        i = 1
        do while (i <= len(text))
            if (text(i:i) == '\') i = i + 1
            plain = plain//text(i:i)
            i = i + 1
        end do
    end function unquoted

end program test_entry
