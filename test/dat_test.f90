module dat_test
    !! Working directory, environment and links for tests.
    use, intrinsic :: iso_c_binding, only: c_int, c_null_char
    use dat_commands, only: dat_run
    use fortstd_string, only: string_t
    use fx_cache_fs, only: cache_ensure_dir
    use fx_proc, only: proc_exec_silent, proc_file_read, proc_file_write, proc_pid
    use dat_test_ffi, only: c_chdir, c_setenv
    use fortstd_status, only: status_t
    use fortstd_system, only: file_set_permissions, link_create
    implicit none
    private

    public :: go_to, set_variable, make_link, set_mode, new_sandbox
    public :: remove_sandboxes
    public :: dat, write_file, read_file, last_run

contains

    subroutine go_to(path)
        character(len=*), intent(in) :: path

        if (c_chdir(path//c_null_char) /= 0) error stop 'chdir failed'
    end subroutine go_to

    subroutine set_variable(name, value)
        character(len=*), intent(in) :: name, value

        if (c_setenv(name//c_null_char, value//c_null_char, 1_c_int) /= 0) &
            error stop 'setenv failed'
    end subroutine set_variable

    subroutine make_link(target_path, link)
        character(len=*), intent(in) :: target_path, link
        type(status_t) :: status

        call link_create(target_path, link, status)
        if (.not. status%ok()) error stop 'symlink failed'
    end subroutine make_link

    subroutine set_mode(path, mode)
        character(len=*), intent(in) :: path
        integer, intent(in) :: mode
        type(status_t) :: status

        call file_set_permissions(path, mode, status)
        if (.not. status%ok()) error stop 'chmod failed'
    end subroutine set_mode

    !! A new directory with data, run and cache. The test continues in run.
    function new_sandbox(name) result(root)
        character(len=*), intent(in) :: name
        character(len=:), allocatable :: root
        integer :: ierr

        root = sandboxes()//'/'//name
        call cache_ensure_dir(root//'/data', ierr)
        call cache_ensure_dir(root//'/run', ierr)
        call set_variable('DAT_DATA', root//'/data')
        call set_variable('XDG_CACHE_HOME', root//'/cache')
        call set_variable('ELAB_URL', '')
        call set_variable('ELAB_KEY', '')
        call go_to(root//'/run')
    end function new_sandbox

    function sandboxes() result(path)
        character(len=:), allocatable :: path
        character(len=16) :: number

        write (number, '(i0)') proc_pid()
        path = '/tmp/dat-test-'//trim(number)
    end function sandboxes

    subroutine remove_sandboxes()
        character(len=64) :: argv(3)
        integer :: code

        call go_to('/')
        argv(1) = 'rm'
        argv(2) = '-rf'
        argv(3) = sandboxes()
        call proc_exec_silent(argv, 3, code)
        if (code /= 0) error stop 'cannot remove the test directories'
    end subroutine remove_sandboxes

    !! Run one dat command with up to two arguments.
    integer function dat(command, first, second) result(code)
        character(len=*), intent(in) :: command
        character(len=*), intent(in), optional :: first, second
        type(string_t), allocatable :: args(:)
        integer :: n

        n = 1
        if (present(first)) n = 2
        if (present(second)) n = 3
        allocate (args(n))
        args(1)%s = command
        if (present(first)) args(2)%s = first
        if (present(second)) args(3)%s = second
        call dat_run(args, code)
    end function dat

    subroutine write_file(path, text)
        character(len=*), intent(in) :: path, text
        integer :: ierr

        call proc_file_write(path, text, len(text), ierr)
        if (ierr /= 0) error stop 'cannot write a test file'
    end subroutine write_file

    !! The content of a file, or (absent).
    function read_file(path) result(text)
        character(len=*), intent(in) :: path
        character(len=:), allocatable :: text
        integer :: n, ierr
        logical :: exists

        text = '(absent)'
        inquire (file=path, exist=exists)
        if (exists) call proc_file_read(path, text, n, ierr)
    end function read_file

    !! The name of the run in metadata.json, read without the code under test.
    function last_run() result(run)
        character(len=22) :: run
        character(len=:), allocatable :: text
        integer :: at
        character(len=*), parameter :: KEY = new_line('a')//'  "run": "'

        run = ''
        text = read_file('metadata.json')
        at = index(text, KEY)
        if (at > 0) run = text(at + len(KEY):at + len(KEY) + 21)
    end function last_run

end module dat_test
