program test_runs
    use dat_test, only: remove_sandboxes, go_to, set_variable, make_link, &
        set_mode, new_sandbox, dat, write_file, read_file, last_run
    use fortstd_test, only: test_suite_t, test_suite_init, test_assert, &
        test_assert_equal_int, test_assert_equal_str, test_suite_summary, &
        test_suite_exit
    use fortstd_system, only: file_is_program, folder_list
    use fortstd_status, only: status_t
    use fortstd_string, only: string_list_t
    use fx_cache_fs, only: cache_ensure_dir
    use fx_proc, only: proc_scan_files
    implicit none
    type(test_suite_t) :: s

    call test_suite_init(s, 'runs')
    call two_runs_with_equal_names('local', '')
    call two_runs_with_equal_names('remote', ':local:')
    call whole_directory('local', '')
    call whole_directory('remote', ':local:')
    call repeated_push()
    call failed_push()
    call damaged_store()
    call incomplete_remote()
    call pull_inputs()
    call wrong_arguments()
    call remove_sandboxes()
    call test_suite_summary(s)
    call test_suite_exit(s)

contains

    subroutine equal(expected, path, label)
        character(len=*), intent(in) :: expected, path, label

        call test_assert_equal_str(s, expected, read_file(path), label)
    end subroutine equal

    subroutine two_runs_with_equal_names(kind, prefix)
        character(len=*), intent(in) :: kind, prefix
        character(len=:), allocatable :: root
        character(len=22) :: first, second

        root = new_sandbox('two-'//kind)
        call set_variable('DAT_DATA', prefix//root//'/data')
        call test_assert_equal_int(s, 0, dat('commit', '-m', 'one'), &
            kind//': commit 1')
        call write_file('out.nc', 'first result')
        call test_assert_equal_int(s, 0, dat('push'), kind//': push 1')
        first = last_run()
        call test_assert_equal_int(s, 0, dat('commit', '-m', 'two'), &
            kind//': commit 2')
        call write_file('out.nc', 'second result')
        call test_assert_equal_int(s, 0, dat('push'), kind//': push 2')
        second = last_run()
        call test_assert(s, first < second, kind//': names follow the time')
        call test_assert_equal_int(s, 0, dat('list'), kind//': list')
        call cache_dir(root//'/elsewhere')
        call go_to(root//'/elsewhere')
        call test_assert_equal_int(s, 0, dat('pull', first), kind//': pull 1')
        call test_assert_equal_int(s, 0, dat('pull', second), kind//': pull 2')
        call equal('first result', first//'/out.nc', kind//': result 1')
        call equal('second result', second//'/out.nc', kind//': result 2')
        call test_assert(s, index(read_file(first//'/metadata.json'), &
            '"title": "one"') > 0, kind//': description 1')
        call test_assert(s, index(read_file(first//'/metadata.json'), &
            '"status": "finished"') > 0, kind//': stored status')
        call test_assert_equal_int(s, 1, dat('pull', first), &
            kind//': an existing directory is not replaced')
        call test_assert_equal_int(s, 1, dat('pull', '20200101-000000-abcdef'), &
            kind//': unknown run')
        if (kind == 'remote') call test_assert_equal_int(s, 0, &
            file_count(root//'/cache/dat/transfer'), 'no transfer copy is left')
    end subroutine two_runs_with_equal_names

    subroutine whole_directory(kind, prefix)
        character(len=*), intent(in) :: kind, prefix
        character(len=:), allocatable :: root, run

        root = new_sandbox('whole-'//kind)
        call set_variable('DAT_DATA', prefix//root//'/data')
        call cache_dir('a/b/empty')
        call cache_dir('a c')
        call write_file('a/b/deep', 'deep')
        call write_file('a/b/empty file', '')
        call write_file('a c/.hidden', 'hidden')
        call write_file('a/same', 'deep')
        call write_file('program', 'x')
        call set_mode('program', int(o'755'))
        call write_file(root//'/big', 'linked content')
        call make_link(root//'/big', 'linked')
        call cache_dir('.dat')
        call write_file('.dat/own', 'not part of the run')
        call test_assert_equal_int(s, 0, dat('push'), kind//': push')
        run = last_run()
        call cache_dir(root//'/elsewhere')
        call go_to(root//'/elsewhere')
        call test_assert_equal_int(s, 0, dat('pull', run), kind//': pull')
        call go_to(run)
        call equal('deep', 'a/b/deep', kind//': nested file')
        call equal('deep', 'a/same', kind//': equal content twice')
        call equal('', 'a/b/empty file', kind//': empty file')
        call equal('hidden', 'a c/.hidden', kind//': hidden file')
        call equal('linked content', 'linked', kind//': linked file')
        call equal('(absent)', '.dat/own', kind//': own directory')
        call test_assert(s, file_is_program('program'), kind//': program')
        call test_assert(s, .not. file_is_program('linked'), kind//': data')
        call test_assert(s, can_be_listed('a/b/empty'), kind//': empty directory')
        call test_assert_equal_int(s, 7, file_count('.'), kind//': nothing else')
    end subroutine whole_directory

    subroutine repeated_push()
        character(len=:), allocatable :: root
        character(len=22) :: first, second

        root = new_sandbox('repeated')
        call write_file('out', '1')
        call test_assert_equal_int(s, 0, dat('push'), 'push without commit')
        first = last_run()
        call test_assert_equal_int(s, 0, dat('push'), 'push again')
        call test_assert_equal_str(s, first, last_run(), 'equal content, same run')
        call test_assert_equal_int(s, 1, file_count(root//'/data/.dat/runs'), &
            'one record')
        call write_file('out', '2')
        call test_assert_equal_int(s, 0, dat('push'), 'push of new content')
        second = last_run()
        call test_assert(s, first /= second, 'new content, new run')
        call test_assert_equal_int(s, 0, dat('pull', first), 'pull the first')
        call equal('1', first//'/out', 'the first run is unchanged')
    end subroutine repeated_push

    subroutine failed_push()
        character(len=:), allocatable :: root

        root = new_sandbox('failed')
        call test_assert_equal_int(s, 0, dat('commit', '-m', 'run'), 'commit')
        call write_file('out', '1')
        call cache_dir(root//'/inputs')
        call make_link(root//'/inputs', 'inputs')
        call test_assert_equal_int(s, 1, dat('push'), 'linked directory')
        call unfinished(root, 'linked directory')

        root = new_sandbox('broken')
        call test_assert_equal_int(s, 0, dat('commit', '-m', 'run'), 'commit')
        call make_link('nowhere', 'broken')
        call test_assert_equal_int(s, 1, dat('push'), 'broken link')
        call unfinished(root, 'broken link')

        root = new_sandbox('unreadable')
        call test_assert_equal_int(s, 0, dat('commit', '-m', 'run'), 'commit')
        call write_file('secret', 'x')
        call set_mode('secret', 0)
        call test_assert_equal_int(s, 1, dat('push'), 'unreadable file')
        call unfinished(root, 'unreadable file')

        root = new_sandbox('no-storage')
        call set_variable('DAT_DATA', root//'/unmounted')
        call test_assert_equal_int(s, 0, dat('commit', '-m', 'run'), 'commit')
        call test_assert_equal_int(s, 1, dat('push'), 'missing storage')
        call unfinished(root, 'missing storage')
        call equal('(absent)', root//'/unmounted', 'the storage is not created')
        call test_assert_equal_int(s, 1, dat('list'), 'list of a missing storage')

        root = new_sandbox('no-remote')
        call set_variable('DAT_DATA', 'no-such-remote-of-dat:data')
        call test_assert_equal_int(s, 0, dat('commit', '-m', 'run'), 'commit')
        call test_assert_equal_int(s, 1, dat('push'), 'unknown remote')
        call unfinished(root, 'unknown remote')
    end subroutine failed_push

    subroutine unfinished(root, label)
        character(len=*), intent(in) :: root, label

        call test_assert(s, index(read_file('metadata.json'), &
            '"status": "running"') > 0, label//': the run stays running')
        call test_assert_equal_int(s, 0, file_count(root//'/data/.dat/runs'), &
            label//': no record')
    end subroutine unfinished

    !! Flip the content of the stored files, keeping their size.
    subroutine damaged_store()
        character(len=:), allocatable :: root, files(:), text
        character(len=22) :: run
        integer :: i, n, ierr

        root = new_sandbox('damaged')
        call write_file('out', 'right')
        call test_assert_equal_int(s, 0, dat('push'), 'push')
        run = last_run()
        call proc_scan_files(root//'/data/.dat/store/blobs', files, n, ierr)
        do i = 1, n
            text = read_file(trim(files(i)))
            if (text /= 'right') cycle
            call set_mode(trim(files(i)), int(o'644'))
            call write_file(trim(files(i)), 'wrong')
            call set_mode(trim(files(i)), int(o'444'))
        end do
        call test_assert_equal_int(s, 1, dat('pull', run), 'damaged file')
        call equal('(absent)', run//'/out', 'nothing damaged is restored')
        call set_variable('DAT_DATA', ':local:'//root//'/data')
        call test_assert_equal_int(s, 1, dat('pull', run), 'damaged remote file')
        call equal('(absent)', run//'/out', 'nothing damaged is fetched')
    end subroutine damaged_store

    subroutine incomplete_remote()
        character(len=:), allocatable :: root, files(:)
        character(len=22) :: run
        integer :: i, n, ierr, unit

        root = new_sandbox('incomplete')
        call set_variable('DAT_DATA', ':local:'//root//'/data')
        call write_file('out', 'result')
        call test_assert_equal_int(s, 0, dat('push'), 'push')
        run = last_run()
        call proc_scan_files(root//'/data/.dat/store/blobs', files, n, ierr)
        do i = 1, n
            if (read_file(trim(files(i))) /= 'result') cycle
            open (newunit=unit, file=trim(files(i)))
            close (unit, status='delete')
        end do
        call test_assert_equal_int(s, 1, dat('pull', run), 'missing remote file')
        call equal('(absent)', run//'/metadata.json', 'no partial run')
    end subroutine incomplete_remote

    subroutine pull_inputs()
        character(len=:), allocatable :: root

        root = new_sandbox('inputs')
        call cache_dir(root//'/data/in/sub')
        call write_file(root//'/data/in/sub/grid', 'grid')
        call write_file(root//'/data/in/config', 'config')
        call write_file(root//'/large', 'linked')
        call make_link(root//'/large', root//'/data/in/large')
        call write_file(root//'/secret', 'secret')
        call test_assert_equal_int(s, 0, dat('pull', 'in/'), 'pull inputs')
        call equal('grid', 'sub/grid', 'nested input')
        call equal('linked', 'large', 'linked input')
        call test_assert_equal_int(s, 0, dat('pull', 'in'), 'equal files')
        call write_file('config', 'edited')
        call test_assert_equal_int(s, 1, dat('pull', 'in'), 'different file')
        call equal('edited', 'config', 'the edited file stays')
        call test_assert_equal_int(s, 1, dat('pull', 'nothing'), 'missing path')
        call test_assert_equal_int(s, 1, dat('pull', '../'), 'parent')
        call test_assert_equal_int(s, 1, dat('pull', 'in/../..'), 'hidden parent')
        call test_assert_equal_int(s, 1, dat('pull', root), 'absolute path')
        call test_assert_equal_int(s, 1, dat('pull', '.'), 'whole storage')
        call equal('(absent)', 'secret', 'nothing from outside')
    end subroutine pull_inputs

    subroutine wrong_arguments()
        character(len=:), allocatable :: root

        root = new_sandbox('arguments')
        call test_assert_equal_int(s, 2, dat('fetch'), 'unknown command')
        call test_assert_equal_int(s, 2, dat('pull'), 'pull without path')
        call test_assert_equal_int(s, 2, dat('commit', 'text'), 'commit without -m')
        call test_assert_equal_int(s, 2, dat('push', 'x'), 'push with argument')
        call test_assert_equal_int(s, 1, dat('commit', '-m', ' '), 'no title')
        call equal('(absent)', 'metadata.json', 'nothing is written')
    end subroutine wrong_arguments

    subroutine cache_dir(path)
        character(len=*), intent(in) :: path
        integer :: ierr

        call cache_ensure_dir(path, ierr)
        if (ierr /= 0) error stop 'mkdir failed'
    end subroutine cache_dir

    integer function file_count(path) result(n)
        character(len=*), intent(in) :: path
        character(len=:), allocatable :: files(:)
        integer :: ierr

        call proc_scan_files(path, files, n, ierr)
        if (ierr /= 0) n = 0
    end function file_count

    logical function can_be_listed(path)
        character(len=*), intent(in) :: path
        type(string_list_t) :: names
        integer, allocatable :: kinds(:)
        type(status_t) :: status

        call folder_list(path, names, kinds, status)
        can_be_listed = status%ok()
    end function can_be_listed

end program test_runs
